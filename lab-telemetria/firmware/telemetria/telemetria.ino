// Firmware de ejemplo para el Arduino del banco de ensayos.
// Envía mediciones por USB con el protocolo de la app (ver README).
//
// ESTADO: PLANTILLA. Los sensores y escalas son provisorios hasta definir el hardware.
//
// SEGURIDAD ELÉCTRICA:
//  - Las salidas analógicas del CFW500 son 0-10 V. El Arduino Uno admite como máximo 5 V
//    en sus entradas: usar divisor resistivo (ej. 10k/10k) y, mejor aún, un diodo de protección.
//  - NUNCA conectar tensión de red ni la salida de potencia del variador al Arduino.
//    Para medir del lado de red usar sensores aislados (transformador de corriente, etc.).

const unsigned long PERIODO_MUESTRA_MS = 50;       // 20 muestras por segundo
const unsigned long PERIODO_ENCABEZADO_MS = 2000;  // se repite para que la PC lo reciba aunque se conecte tarde

// Nombres y unidades de cada campo. Solo letras, números y '_'; unidad entre corchetes.
const char ENCABEZADO[] = "H,t_ms,velocidad[rpm],corriente[A]";

// Escalas (A COMPLETAR según cómo se configuren las salidas analógicas del CFW500)
const float VREF = 5.0;                 // tensión de referencia del ADC
const float FACTOR_DIVISOR = 2.0;       // divisor 10k/10k: 10 V en el variador -> 5 V en el pin
const float RPM_A_10V = 1500.0;         // rpm que representa 10 V en la AO configurada como velocidad
const float AMPERES_A_10V = 5.0;        // A que representa 10 V en la AO configurada como corriente

const uint8_t PIN_VELOCIDAD = A0;
const uint8_t PIN_CORRIENTE = A1;

unsigned long ultimaMuestra = 0;
unsigned long ultimoEncabezado = 0;

uint8_t checksum(const char* s) {
  uint8_t x = 0;
  while (*s) x ^= (uint8_t)*s++;
  return x;
}

void enviar(const char* payload) {
  uint8_t cs = checksum(payload);
  Serial.print(payload);
  Serial.print('*');
  if (cs < 0x10) Serial.print('0');
  Serial.println(cs, HEX);
}

float leerVoltios(uint8_t pin) {
  return analogRead(pin) * (VREF / 1023.0) * FACTOR_DIVISOR;
}

void setup() {
  Serial.begin(115200);
}

void loop() {
  unsigned long ahora = millis();

  if (ahora - ultimoEncabezado >= PERIODO_ENCABEZADO_MS) {
    enviar(ENCABEZADO);
    ultimoEncabezado = ahora;
  }

  if (ahora - ultimaMuestra >= PERIODO_MUESTRA_MS) {
    ultimaMuestra += PERIODO_MUESTRA_MS;  // evita deriva acumulada del período

    float rpm = leerVoltios(PIN_VELOCIDAD) / 10.0 * RPM_A_10V;
    float amp = leerVoltios(PIN_CORRIENTE) / 10.0 * AMPERES_A_10V;

    // En AVR, sprintf no soporta %f: se convierte cada float con dtostrf.
    char sRpm[12], sAmp[12], linea[64];
    dtostrf(rpm, 1, 1, sRpm);
    dtostrf(amp, 1, 2, sAmp);
    snprintf(linea, sizeof(linea), "D,%lu,%s,%s", ahora, sRpm, sAmp);
    enviar(linea);
  }
}
