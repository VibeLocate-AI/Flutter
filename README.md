# VibeLocate AI — Flutter app

A real-estate app for Dubai where people search for a home by the **vibe** they want, not only by filters. The app sends the request to an AI search engine, shows matching properties on a list and a map, and includes an AI property assistant you can chat with in Arabic or English.

![Flutter](https://img.shields.io/badge/Flutter-Dart-02569B?logo=flutter&logoColor=white)
![Architecture](https://img.shields.io/badge/Architecture-Clean%20(data%20%7C%20domain%20%7C%20presentation)-5D9175)
![Backend](https://img.shields.io/badge/Backend-Laravel%20REST%20API-FF2D20)
![i18n](https://img.shields.io/badge/Locales-AR%20%7C%20EN-F59E0B)
![Theme](https://img.shields.io/badge/Theme-Light%20%7C%20Dark-333333)

## Features

| Area | What it does |
|---|---|
| **AI vibe search** | Describe the place you want in your own words; the AI search returns matching properties. |
| **AI property assistant** | A chat screen (Arabic and English) that turns messages into property searches, shows results as cards, and answers questions about using the app. |
| **AI vibe report** | AI scores for the area around a property, based on its location. |
| **Properties** | Listings, property details, and adding a property with photos and location. |
| **Map** | Properties and nearby places on an interactive map (`flutter_map`). |
| **Agents** | Agent registration, onboarding status, dashboard and profile. |
| **Authentication** | Email sign-up and login, Google sign-in, email verification, forgot and reset password, remember me. |
| **Security** | Two-factor authentication (TOTP) with QR code setup for authenticator apps, active sessions, change password. |
| **More** | Favorites, reviews, notifications, profile, settings, onboarding, currency conversion. |

The app has 40+ screens, Arabic (RTL) and English, and light and dark themes.

## Architecture

Each feature follows a clean-architecture layout:

```text
lib/
├── app/                 # app widget, navigation
├── core/                # network, storage, theme, localization, location, shared widgets
└── features/
    └── <feature>/
        ├── data/        # remote data sources, models, repository implementations
        ├── domain/      # entities, repository contracts, use cases
        └── presentation/# pages and widgets
```

Features: `agent`, `assistant`, `auth`, `favorites`, `home`, `map`, `notifications`, `onboarding`, `profile`, `properties`, `reviews`, `security`, `settings`.

## Tech stack

| Package | Purpose |
|---|---|
| `get` | State management and dependency injection |
| `http` | REST API calls to the Laravel backend |
| `flutter_secure_storage`, `shared_preferences` | Tokens and settings |
| `google_sign_in` | Google login |
| `easy_localization` | Arabic and English |
| `flutter_map`, `latlong2`, `geolocator`, `geocoding` | Maps and location |
| `qr_flutter` | QR code for two-factor setup |
| `image_picker` | Property photos |

## Getting started

```bash
flutter pub get
flutter run
```

The API base URL is set in `lib/core/constants/api_endpoints.dart`.

## Team

Built during the TAQAT program by an 8-person team (backend, web frontend, UI/UX, AI and mobile). This repository is the mobile app.
