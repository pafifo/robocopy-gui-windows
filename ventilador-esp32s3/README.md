# Ventilador de techo FanLamp Pro → Home Assistant → Google Home

Usa un ESP32-S3 como **proxy Bluetooth**. Así Home Assistant envía los mismos comandos BLE que la app FanLamp Pro, y desde Home Assistant se expone el ventilador a Google Home ("Hey Google").

No hay que abrir el ventilador ni tocar los 220 V.

```
Google Home ⇄ Home Assistant (integración ha-ble-adv) ⇄ WiFi ⇄ ESP32-S3 (ble_adv_proxy) ⇄ BLE ⇄ Ventilador
```

## Requisitos

- Home Assistant **2026.8.3 o superior** (mínimo declarado por ha-ble-adv en su `hacs.json`).
- HACS 2.0.1 o superior.
- Complemento ESPHome Builder en Home Assistant.
- Un ESP32-S3 alimentado por USB, ubicado cerca del ventilador (en la misma habitación).

## Paso 1: flashear el ESP32-S3

1. En ESPHome Builder, crea un dispositivo nuevo y pega el contenido de `ventilador-ble-proxy.yaml`.
2. Agrega a tu `secrets.yaml` las claves de `secrets.example.yaml`, con tus valores.
3. Si tu placa no es `esp32-s3-devkitc-1`, ajusta `board:`.
4. Instala por USB la primera vez y después por OTA.
5. Home Assistant detectará el dispositivo ESPHome: acéptalo.

## Paso 2: instalar la integración ha-ble-adv

1. En HACS, agrega el repositorio personalizado `https://github.com/NicoIIT/ha-ble-adv` (tipo Integración).
2. Descarga "BLE ADV Ceiling Fan / Lamps" y **reinicia Home Assistant**.
3. Ve a Ajustes → Dispositivos y servicios → Agregar integración → "BLE ADV Ceiling Fan / Lamps".

## Paso 3: vincular el ventilador

Párate en la misma habitación del ventilador, con el celular que ya lo controla con FanLamp Pro.

- **Método recomendado ("Duplicate Config"):** cuando el asistente lo pida, presiona un botón en la app FanLamp Pro. La integración escucha el comando, detecta la configuración y hace parpadear la luz para confirmarla.
- **Alternativa ("Pairing"):** si no hay ningún control vinculado, la integración intenta vincularse directamente. Ojo: vincular o desvincular puede desvincular la app del celular.

Luego eliges las entidades: luz principal (normalmente CWW, frío/cálido) y ventilador con **6 velocidades**.

## Paso 4: Google Home

Hay dos formas:

- **Nabu Casa (Home Assistant Cloud):** es pagado y es lo más simple. Expón la luz y el ventilador en Ajustes → Asistentes de voz → Expuestos.
- **Integración manual `google_assistant`:** es gratis, pero requiere acceso HTTPS externo a Home Assistant y un proyecto en la consola de Google.

Después, en la app Google Home, vincula "Home Assistant" (o tu proyecto manual) y asigna los dispositivos a una habitación. El Google Home Mini sirve para dar las órdenes por voz.

Ejemplos de comandos de voz: "Hey Google, prende el ventilador", "apaga la luz del ventilador", "pon el ventilador al 50 %". Google maneja la velocidad como porcentaje; con 6 velocidades, cada paso equivale a unos 16,7 %. No he verificado la frase exacta que acepta Google en español para elegir la velocidad.

## Problemas conocidos

- Mensaje "Too many BLE events to process": agrega `window: 20ms` e `interval: 20ms` en `esp32_ble_tracker.scan_parameters`. Esto consume más CPU.
- Si falla la compilación con `use_max_tx_power`, quita esa línea.
- El proxy y la integración deben estar actualizados. El autor indica compatibilidad hacia atrás de solo un mes entre versiones.
- El ESP32-S3 no aparece en la lista de placas probadas por el autor (sí ESP32, ESP32-C3 y ESP32 Mini). Debería funcionar, pero no está confirmado.

## Fuentes

- https://github.com/NicoIIT/ha-ble-adv
- https://github.com/NicoIIT/esphome-ble_adv_proxy
- https://esphome.io/components/bluetooth_proxy.html
