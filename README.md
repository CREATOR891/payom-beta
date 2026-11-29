# PAYOM — Beta 1.0

Мессенджер для Android. Flutter + Supabase.

## Что уже работает
- Регистрация по email и паролю, вход через Google, подтверждение почты
- Обязательный профиль: имя, фамилия, уникальный username, телефон (телефон хранится отдельно и не виден другим)
- Поиск пользователей (username, имя, фамилия, номер) и личные чаты в реальном времени
- Языки: русский, English, Тоҷикӣ

## Запуск на компьютере
```
flutter create --platforms=android --org io.payom --project-name payom .
python3 tool/patch_android.py
flutter pub get
flutter run
```

## Сборка APK через GitHub
1. Создай репозиторий на GitHub и загрузи туда всё содержимое этой папки.
2. Вкладка Actions → Build APK → Run workflow (или просто push в main).
3. Готовый APK скачай из Artifacts → payom-apk.

## Настройка Supabase (один раз)
Authentication → URL Configuration → Redirect URLs: добавить `io.payom.app://login-callback/`

Authentication → Providers:
- Email: включить, Confirm email — включено
- Google: включить, вставить Client ID и Client Secret из Google Cloud Console
  (в Google Cloud в «Authorized redirect URIs» указать адрес вида
  `https://raukffeypzjhylmwvuql.supabase.co/auth/v1/callback`)

## Дальше
Группы и каналы, фото и голосовые сообщения, звонки, PIN и биометрия, PAYOM PLUS, push-уведомления, SMS-подтверждение номера.
