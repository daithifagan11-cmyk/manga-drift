#include <WiFi.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include "time.h"

// ================= USER SETTINGS =================
const char* ssid       = "YOUR_WIFI_SSID";
const char* password   = "YOUR_WIFI_PASSWORD";

// Ireland Timezone: Auto-switches between GMT (winter) and IST (summer)
const char* tzInfo     = "GMT0IST,M3.5.0/1,M10.5.0";
const char* ntpServer1 = "ie.pool.ntp.org";
const char* ntpServer2 = "pool.ntp.org";

// Display Dimensions (128x64 I2C OLED)
#define SCREEN_WIDTH  128
#define SCREEN_HEIGHT 64
#define OLED_RESET    -1

// Optional: Set custom I2C pins if your board doesn't use SDA=21, SCL=22
// #define CUSTOM_SDA 8
// #define CUSTOM_SCL 9
// =================================================

Adafruit_SSD1306 display(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, OLED_RESET);

bool displayReady = false;
unsigned long lastDraw = 0;
unsigned long lastWifiRetry = 0;

void setup() {
  Serial.begin(115200);
  delay(200);

#if defined(CUSTOM_SDA) && defined(CUSTOM_SCL)
  Wire.begin(CUSTOM_SDA, CUSTOM_SCL);
#else
  Wire.begin(); // Default ESP32: SDA = 21, SCL = 22
#endif

  // Auto-detect I2C address (0x3C is most common, 0x3D is alternate)
  if (display.begin(SSD1306_SWITCHCAPVCC, 0x3C)) {
    displayReady = true;
    Serial.println("OLED initialized at 0x3C");
  } else if (display.begin(SSD1306_SWITCHCAPVCC, 0x3D)) {
    displayReady = true;
    Serial.println("OLED initialized at 0x3D");
  } else {
    Serial.println("ERROR: OLED not found at 0x3C or 0x3D. Check SDA/SCL/VCC/GND wiring.");
  }

  // Boot splash screen (trucker dash gauge style)
  if (displayReady) {
    display.clearDisplay();
    display.drawRect(0, 0, 128, 64, SSD1306_WHITE);
    display.fillRect(0, 0, 128, 14, SSD1306_WHITE);
    display.setTextColor(SSD1306_BLACK);
    display.setTextSize(1);
    display.setCursor(16, 3);
    display.print("EIRE RIG CLOCK");

    display.setTextColor(SSD1306_WHITE);
    display.setCursor(14, 28);
    display.print("LINKING GPS/NTP...");
    display.display();
  }

  // Start Wi-Fi (non-blocking timeout after 10s so screen never freezes)
  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);
  Serial.print("Connecting to WiFi");

  unsigned long startAttempt = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - startAttempt < 10000) {
    delay(250);
    Serial.print(".");
  }

  if (WiFi.status() == WL_CONNECTED) {
    Serial.println("\nWiFi Connected! IP: " + WiFi.localIP().toString());
  } else {
    Serial.println("\nWiFi timed out - will keep retrying in background.");
  }

  // Configure Ireland NTP Timezone
  configTzTime(tzInfo, ntpServer1, ntpServer2);
}

void loop() {
  // Reconnect Wi-Fi silently in background if dropped
  if (WiFi.status() != WL_CONNECTED && millis() - lastWifiRetry > 15000) {
    lastWifiRetry = millis();
    WiFi.disconnect();
    WiFi.begin(ssid, password);
  }

  // Refresh dashboard every 200ms
  if (displayReady && (millis() - lastDraw >= 200)) {
    lastDraw = millis();
    drawTruckerDash();
  }
}

void drawTruckerDash() {
  struct tm timeinfo;
  bool hasTime = getLocalTime(&timeinfo, 10);

  display.clearDisplay();

  // Outer Heavy Instrument Bezel
  display.drawRect(0, 0, 128, 64, SSD1306_WHITE);

  // ================= TOP HEADER BAR =================
  // Inverted high-contrast trucker badge on top-left
  display.fillRect(2, 2, 54, 11, SSD1306_WHITE);
  display.setTextColor(SSD1306_BLACK);
  display.setTextSize(1);
  display.setCursor(6, 4);
  display.print("EIRE-TZ");

  // Timezone & Link Status on top-right
  display.setTextColor(SSD1306_WHITE);
  if (hasTime) {
    char tzAbbr[6];
    strftime(tzAbbr, sizeof(tzAbbr), "%Z", &timeinfo); // Shows "GMT" or "IST"
    display.setCursor(61, 4);
    display.print(tzAbbr);
  } else {
    display.setCursor(61, 4);
    display.print("---");
  }

  // Signal / Link indicator (kept inside x=127 bezel)
  display.setCursor(89, 4);
  if (WiFi.status() == WL_CONNECTED) {
    display.print("[LINK]");
  } else {
    display.print("[NO-W]");
  }

  display.drawFastHLine(0, 14, 128, SSD1306_WHITE);

  // ================= MAIN DIGITAL READOUT =================
  if (!hasTime) {
    display.setTextSize(2);
    display.setCursor(16, 25);
    display.print("--:--");
    display.setTextSize(1);
    display.setCursor(18, 49);
    display.print("WAITING FOR SYNC");
    display.display();
    return;
  }

  char hourStr[3], minStr[3], secStr[3];
  strftime(hourStr, sizeof(hourStr), "%H", &timeinfo);
  strftime(minStr,  sizeof(minStr),  "%M", &timeinfo);
  strftime(secStr,  sizeof(secStr),  "%S", &timeinfo);

  // Oversized Hours & Minutes (Left-Center)
  display.setTextSize(3);
  display.setCursor(6, 19);
  display.print(hourStr);

  // Solid Trucker-Dash Colon (pulses cleanly every second)
  if (timeinfo.tm_sec % 2 == 0) {
    display.fillRect(45, 23, 4, 4, SSD1306_WHITE);
    display.fillRect(45, 32, 4, 4, SSD1306_WHITE);
  }

  display.setCursor(53, 19);
  display.print(minStr);

  // Right-Side Seconds Box (Tachometer Sub-Dial Style)
  display.drawRect(93, 16, 31, 27, SSD1306_WHITE);
  display.setTextSize(1);
  display.setCursor(100, 18);
  display.print("SEC");
  display.setTextSize(2);
  display.setCursor(98, 27);
  display.print(secStr);

  // ================= SEGMENTED SECONDS TACH BAR =================
  // 12 segments across the width (each block = 5 seconds)
  int activeBlocks = (timeinfo.tm_sec + 4) / 5;
  for (int i = 0; i < 12; i++) {
    int x = 5 + (i * 10);
    if (i < activeBlocks) {
      display.fillRect(x, 45, 8, 5, SSD1306_WHITE);
    } else {
      display.drawRect(x, 45, 8, 5, SSD1306_WHITE);
    }
  }

  // ================= BOTTOM LOGBOOK DATE BAR =================
  display.drawFastHLine(0, 52, 128, SSD1306_WHITE);

  char dayStr[10], dateStr[16];
  strftime(dayStr,  sizeof(dayStr),  "%a",       &timeinfo); // e.g., SAT
  strftime(dateStr, sizeof(dateStr), "%d %b %Y", &timeinfo); // e.g., 12 DEC 2026

  // Uppercase Day Tag
  for (int i = 0; dayStr[i]; i++) dayStr[i] = toupper(dayStr[i]);
  for (int i = 0; dateStr[i]; i++) dateStr[i] = toupper(dateStr[i]);

  display.setTextSize(1);
  display.setCursor(6, 55);
  display.print(dayStr);

  display.setCursor(32, 55);
  display.print("|");

  display.setCursor(44, 55);
  display.print(dateStr);

  display.display();
}
