"""Патч AndroidManifest после `flutter create`: интернет, название и deep link для Supabase Auth."""
import pathlib
import re

p = pathlib.Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text(encoding='utf-8')

if 'android.permission.INTERNET' not in s:
    s = s.replace(
        '<application',
        '<uses-permission android:name="android.permission.INTERNET"/>\n    <application',
        1,
    )

s = re.sub(r'android:label="[^"]*"', 'android:label="PAYOM"', s, count=1)

if 'login-callback' not in s:
    deep = '''<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="io.payom.app" android:host="login-callback"/>
            </intent-filter>
        </activity>'''
    s = s.replace('</activity>', deep, 1)

p.write_text(s, encoding='utf-8')
print('AndroidManifest patched')
