# PaperTrails

PaperTrails is a Flutter OCR app for scanning, editing, organizing and exporting handwritten or printed notes. It uses Google ML Kit as an on-device fallback and a Flask backend with Google Gemini and Zemberek for Turkish-aware OCR.

## Features

- Capture images with the camera or select them from the gallery
- Crop and reprocess scanned pages
- Edit OCR text and add lecture codes, notes and tags
- Build multi-page OCR documents
- Save scanned pages locally with SQLite
- Auto-save OCR results automatically
- Search, filter, sort, edit and delete saved records
- Export documents as PDF, text or both
- Share generated documents
- Receive notifications for OCR completion, OCR errors and exports
- Choose a light, dark or system theme

## Project layout

```text
lib/
  main.dart
  models/              OCR record model
  pages/               Camera, crop, result, records and settings pages
  services/            Database, OCR, PDF and notification services
  theme/               Theme provider
backend/
  flask_service.py     Flask OCR API
  requirements.txt     Python dependencies
  zemberek-full.jar    Zemberek NLP library
assets/
  fonts/               Fonts used in generated PDFs
  icons/               App icons
test/
  widget_test.dart     Widget and service tests
```

## Requirements

### Flutter app

- Flutter 3.50 or newer
- Dart 3.8 or newer
- Android, iOS or desktop tooling for your target platform

### OCR backend

- Python 3.11 or newer
- Java 11 or newer
- A Google GenAI API key
- Zemberek `zemberek-full.jar`

## Setup

### 1. Configure the Flutter app

Create a `.env` file in the project root:

```dotenv
BACKEND_URL=http://YOUR_MACHINE_IP:5000/ocr
```

Use your computer's LAN IP when running the app on a physical phone. `localhost` refers to the phone or emulator itself.

Install packages:

```bash
flutter pub get
```

### 2. Configure the backend

Place `zemberek-full.jar` in `backend/`.

Create `backend/.env`:

```dotenv
GENAI_API_KEY=your_api_key_here
# Optional:
# GEMINI_MODEL=your_model_name
```

Create and activate a virtual environment:

```bash
cd backend
python -m venv .venv

# Windows
.venv\Scripts\activate

# macOS/Linux
source .venv/bin/activate
```

Install dependencies:

```bash
pip install -r requirements.txt
```

Start the backend:

```bash
python flask_service.py
```

The API listens on `0.0.0.0:5000`. Check it with:

```bash
curl http://localhost:5000/health
```

### 3. Run the app

From the project root:

```bash
flutter devices
flutter run
```

To run the Windows desktop app:

```bash
flutter run -d windows
```

## App settings

Open **Settings** to manage:

- Theme and text size
- Crop aspect ratio
- Export format
- File-name pattern
- Export destination
- Notifications and notification sound
- Android notification vibration
- Auto-save
- Clearing saved records or resetting the app

Notification toggles require permission from the operating system. Vibration is controlled separately on Android.

## Auto-save behavior

Auto-save is enabled by default. When OCR returns text, PaperTrails writes the result to its local SQLite database immediately.

- Reprocessing or editing a page updates the existing record
- Multi-page documents remain a single workflow instead of creating duplicate records
- Turning Auto-save off saves a result only when **Save & Close** is used
- Failed saves are reported with a message and do not prevent OCR text from being viewed

## OCR API

### `POST /ocr`

Request:

```json
{
  "image": "<base64-encoded image>"
}
```

Success:

```json
{
  "text": "Corrected OCR text",
  "raw_text": "Raw OCR text",
  "correction_method": "zemberek"
}
```

### `GET /health`

Returns the status of the Flask server, JVM, Zemberek morphology and spell checker.

## Testing

Run the Flutter test suite:

```bash
flutter test
```

Check for analyzer issues:

```bash
flutter analyze
```

## Troubleshooting

- **The app cannot reach the backend:** verify `BACKEND_URL`, firewall rules and that the phone is on the same network.
- **The backend exits while starting:** confirm `GENAI_API_KEY` and `backend/zemberek-full.jar` exist.
- **JPype reports a JVM issue:** verify Java is installed and available on `PATH`.
- **The app has no notification permission:** enable notifications for PaperTrails in system settings.
- **PDF text renders incorrectly:** rebuild after confirming the font files exist in `assets/fonts/`.

## License

See [LICENSE](LICENSE).
