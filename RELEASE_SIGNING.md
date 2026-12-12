# Android Release Signing

No public release keystore is included in this repository. The Gradle release build intentionally fails instead of falling back to debug signing.

Create a private release keystore outside the source tree. Record the alias and passwords in a password manager and back up the keystore securely.

Run this command in PowerShell:

```powershell
& "$env:JAVA_HOME\bin\keytool.exe" -genkeypair -v -keystore "$env:USERPROFILE\GameHub-release.jks" -storetype JKS -alias gamehub-release -keyalg RSA -keysize 2048 -validity 36500
```

If `JAVA_HOME` is not configured, use the JDK keytool provided with Android Studio or Flutter, for example:

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore "$env:USERPROFILE\GameHub-release.jks" -storetype JKS -alias gamehub-release -keyalg RSA -keysize 2048 -validity 36500
```

Do not print or commit passwords. Create `android/key.properties` from outside source control with:

```text
storeFile=C:/Users/YourName/GameHub-release.jks
storePassword=YOUR_STORE_PASSWORD
keyAlias=gamehub-release
keyPassword=YOUR_KEY_PASSWORD
```

`android/key.properties` is ignored by Git. Reuse the same keystore and upload key for every future update. Losing it can prevent updates to an already-published package.

Alternative environment variables:

- `GAMEHUB_STORE_FILE`
- `GAMEHUB_STORE_PASSWORD`
- `GAMEHUB_KEY_ALIAS`
- `GAMEHUB_KEY_PASSWORD`
