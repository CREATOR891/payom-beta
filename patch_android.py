"""PAYOM Android permissions, app label and Supabase deep link."""
import pathlib
import re

p = pathlib.Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text(encoding='utf-8')

for permission in (
    'android.permission.INTERNET',
    'android.permission.RECORD_AUDIO',
    'android.permission.CAMERA',
):
    if permission not in s:
        s = s.replace(
            '<application',
            f'<uses-permission android:name="{permission}"/>\n    <application',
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
