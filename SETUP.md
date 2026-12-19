# Care Compass: step-by-step setup

> The app is called **Care Compass** (renamed from TrustLens in December 2026). The project folder, Xcode project, GitHub repository and data address keep the name TrustLens, so nothing needs moving.

This guide takes you from the zip file to the app running on your iPhone. It assumes you haven't used GitHub, Xcode or Terminal before. Allow about an hour, most of it waiting for downloads.

There are four parts:

1. Get the things you need
2. Put the project on GitHub, so the NHS figures update automatically every day
3. Build the app on your Mac
4. Put the app on your iPhone

---

## Updating to version 3

If you already have the app running, this is all you need to do:

1. Quit Xcode.
2. Open **Terminal**, type `cd ~/TrustLens/ios` and press **Return**.
3. Type `git pull` and press **Return** to get the latest files.
4. Type `xcodegen` and press **Return**. You need to do this again because version 3 adds new files and a new settings file (Info.plist).
5. Open **your home folder → TrustLens → ios → TrustLens.xcodeproj** (in Finder: **Go → Home → TrustLens**), check your Team under **Signing & Capabilities**, and press **▶ Run**.

Version 4 updates the same way: pull, run xcodegen in ios/, open the project, set your Team, Run.

Tips:
- **In the Xcode Simulator**, "Use my location" needs a pretend location first. In the Simulator's menu bar choose **Features → Location → Apple** (or **Custom Location**), then tap "Use my location".
- **On a real iPhone**, notifications about new figures only work if **Background App Refresh** is on: **Settings → General → Background App Refresh**.

---

## Part 1: What you need

- **A Mac** running a recent version of macOS. Xcode only runs on a Mac.
- **About 40 GB of free disk space** for Xcode.
- **An Apple ID**, the same one you use for the App Store.
- **A GitHub account.** It's free: sign up at https://github.com/signup.
- **Your iPhone and its cable**, for Part 4.

### 1.1 Install Xcode (start this first, it's slow)

1. Open the **App Store** on your Mac.
2. Search for **Xcode** and click **Get**, then **Install**. It's a large download and can take 30 to 60 minutes.
3. When it finishes, open **Xcode** from your Applications folder.
4. If it asks to install extra components, click **Install** and enter your Mac password.
5. If it asks which platforms you want, tick **iOS** and click **Download & Install**.
6. When you reach the "Welcome to Xcode" window, you can close it.

### 1.2 Unzip the project

1. Find `nhs-app.zip` in your Downloads folder and double-click it. A folder called `nhs-app` appears.
2. Move the `nhs-app` folder somewhere easy to find, such as your **Documents** folder.

---

## Part 2: Put the project on GitHub

GitHub stores the code and runs a small job every day. The job downloads the latest NHS England figures and saves them where the app can read them.

### 2.1 Create the repository

1. Sign in at https://github.com.
2. Click the **+** in the top right corner, then **New repository**.
3. For **Repository name**, type `trustlens` (all lower case).
4. Choose **Public**.
   - The app reads the figures directly from GitHub, and that only works for public repositories.
   - Only the code and NHS England's public statistics go in it. There's nothing private in it.
5. Leave everything else as it is. **Don't** tick "Add a README file".
6. Click **Create repository**.

### 2.2 Show hidden files on your Mac

The project includes a folder called `.github`, which holds the daily job. Folders whose names start with a dot are hidden on a Mac, so you need to show them:

1. Open the `nhs-app` folder in **Finder**.
2. Press **Command + Shift + . (full stop)**. A faded `.github` folder appears.

### 2.3 Upload the files

1. On your new repository's page on GitHub, click the link **uploading an existing file**.
2. In Finder, open the `nhs-app` folder and select everything inside it with **Command + A**. That should be `.github`, `ios`, `pipeline`, `.gitignore`, `README.md` and `SETUP.md`.
   - Upload what's **inside** `nhs-app`, not the `nhs-app` folder itself.
3. Drag the selected items onto the GitHub page and wait for them all to finish uploading.
4. Scroll down and click **Commit changes**.
5. Check that the repository page now lists `.github`, `ios` and `pipeline`. If `.github` is missing, go back to step 2.2 and upload the `.github` folder again on its own.

### 2.4 Let the daily job save its results

1. In your repository, click **Settings** (the last tab along the top).
2. In the left-hand menu, click **Actions**, then **General**.
3. Scroll to **Workflow permissions**, choose **Read and write permissions**, and click **Save**.

### 2.5 Run the job for the first time

1. Click the **Actions** tab at the top of the repository.
   - If GitHub shows a button that says it understands your workflows and asks to enable them, click it.
2. In the left-hand list, click **Update NHS data**.
3. On the right, click **Run workflow**, then click the green **Run workflow** button.
4. A run appears with a yellow dot. Click it to watch. It takes about 5 to 10 minutes.
5. **Green tick:** it worked. Go to the **Code** tab, and you'll see a new `data` folder.
6. **Red cross:** click the step with the red cross, copy the error text and send it to me. As mentioned before, this is the first time the job has run against the real NHS files.

### 2.6 Check the data address

Open this address in your browser, with your GitHub username in place of `YOUR-USERNAME`:

```
https://raw.githubusercontent.com/YOUR-USERNAME/trustlens/main/data/index.json
```

You should see a page of text that starts with `{"generated":`. Keep this tab open: you'll need the address in Part 3.

From now on, the job runs every day by itself. It only saves anything when NHS England publishes new figures, which is usually on the second Thursday of the month.

---

## Part 3: Build the app on your Mac

### 3.1 Install Homebrew and XcodeGen

XcodeGen is a small tool that creates the Xcode project file from the `project.yml` file in the `ios` folder. You install it with Homebrew, a common installer for Mac developer tools.

1. Open **Terminal**. Press **Command + Space**, type `Terminal` and press **Return**.
2. Go to https://brew.sh, copy the install command shown on that page, paste it into Terminal and press **Return**.
3. Enter your Mac password when asked. Nothing appears on screen while you type it, and that's normal. Press **Return** when prompted to continue.
4. When it finishes, look for **Next steps** near the end of the output. It shows one or two commands that start with `echo` or `eval`. Copy each one, paste it into Terminal and press **Return**.
5. Install XcodeGen by typing this and pressing **Return**:
   ```
   brew install xcodegen
   ```

### 3.2 Create the Xcode project

1. In Terminal, type `cd ` (the letters c and d, then a space). Don't press Return yet.
2. Drag the `ios` folder (inside `nhs-app`) from Finder into the Terminal window. Its location appears after `cd `. Now press **Return**.
3. Type this and press **Return**:
   ```
   xcodegen
   ```
   It should end with a line saying the project was created.
4. Type this and press **Return**:
   ```
   open TrustLens.xcodeproj
   ```
   Xcode opens the project.

### 3.3 Point the app at your data

1. In Xcode's left-hand panel, open the **TrustLens** folder and click **AppConfig.swift**.
2. Find this line:
   ```swift
   static let defaultDataBaseURL = "https://raw.githubusercontent.com/YOUR-GITHUB-USER/trustlens/main/data/"
   ```
3. Replace `YOUR-GITHUB-USER` with your GitHub username. Keep the quote marks and the `/` at the end.
4. Press **Command + S** to save.

### 3.4 Sign in to Xcode with your Apple ID

1. In the menu bar, open **Xcode** > **Settings**, then click **Accounts**.
2. Click **+** at the bottom left, choose **Apple ID** and sign in.
3. Close the Settings window.

### 3.5 Set up signing

1. In the left-hand panel, click the blue **TrustLens** project icon at the very top.
2. In the middle panel, under **TARGETS**, click **TrustLens**.
3. Click the **Signing & Capabilities** tab.
4. Tick **Automatically manage signing**.
5. For **Team**, choose your name. It will say "(Personal Team)".
6. Change **Bundle Identifier** from `com.example.trustlens` to something of your own, for example `com.yourname.trustlens`. It can only contain letters, numbers, dots and hyphens.

### 3.6 Try the app in the simulator

1. At the top of the Xcode window, there's a device menu next to the word TrustLens. Click it and choose an iPhone, such as **iPhone 16**.
2. Press the **▶ Run** button, or **Command + R**.
3. The first build takes a minute or two. Then an iPhone simulator opens with the app.
4. **If the build fails:** red errors appear in the left-hand panel. Click the red icon to list them, then copy the messages and send them to me. The code hasn't been built on a Mac before, so a small error or two is likely.

**Quick check:** search for `Leeds` and tap Leeds Teaching Hospitals. You should see A&E, waiting list and cancer sections with charts. Then open the **Local area** tab and try your own postcode.

---

## Part 4: Put the app on your iPhone

### 4.1 Turn on Developer Mode on the iPhone

1. Connect the iPhone to the Mac with the cable.
2. On the iPhone, tap **Trust** if it asks whether to trust this computer, and enter your passcode.
3. On the iPhone, go to **Settings** > **Privacy & Security**, scroll to the bottom and tap **Developer Mode**.
   - If you don't see Developer Mode, do step 4.2 first, then come back. It appears after Xcode has tried to install an app.
4. Turn it on, tap **Restart**, and once the phone restarts, tap **Turn On** and enter your passcode.

### 4.2 Install the app

1. In Xcode's device menu at the top, choose your iPhone (it's listed by name).
2. Press **▶ Run**.
3. The first time, the phone may refuse to open the app with an "Untrusted Developer" message. To fix it:
   - On the iPhone, go to **Settings** > **General** > **VPN & Device Management**.
   - Tap your Apple ID under **Developer App**, then tap **Trust**.
   - Press **▶ Run** in Xcode again.

The app is now on your home screen.

### 4.3 The 7-day limit

With a free Apple ID, apps you install this way stop opening after **7 days**. To refresh it, plug the phone in and press **▶ Run** in Xcode again. Your saved organisations are kept.

To avoid this, or to share the app with other people through TestFlight, you'd need to join the Apple Developer Program, which costs US$99 a year (charged in your local currency).

---

## Monthly data refresh

NHS England's website blocks GitHub's servers, so the data is rebuilt on your Mac instead.
A background job runs at 12:00 on the 15th and 25th of each month (or when the Mac next wakes up),
rebuilds the data and uploads it to GitHub if anything changed. It works from its own copy of the
repo in `~/Library/Application Support/TrustLens/repo`, because macOS does not let background jobs
read the Documents folder.

- Log: `~/Library/Logs/TrustLens-data.log`
- Run it by hand: `~/TrustLens/scripts/refresh-data.sh` (works from either copy)

## Updating to a new version

When I send you a new zip:

1. **GitHub:** on the **Code** tab, click **Add file** > **Upload files**, and drag in the `pipeline` and `ios` folders from the new zip. Click **Commit changes**. If `.github/workflows/update-data.yml` changed too, edit it on GitHub as in step 2.3.
2. **Run the job again:** **Actions** > **Update NHS data** > **Run workflow**. New versions often add new data files. For example, this version adds the hospital locations used by "Use my location" and the rankings.
3. **Mac:** replace your `ios` folder with the new one. In Terminal, `cd` into it as in step 3.2, then run `xcodegen` again. You need to do this whenever files are added, or Xcode won't see them.
4. Re-do step 3.3 (your data address in `AppConfig.swift`), then press **▶ Run**.

The first time you tap **Use my location**, iPhone asks for permission. In the simulator, you can set a pretend location from the simulator's menu: **Features** > **Location**.

---

## If something goes wrong

| What you see | What to do |
|---|---|
| The GitHub job has a red cross | Open the run, click the failed step and send me the error text. |
| The **About** tab in the app says it couldn't read the data source | Check the address in `AppConfig.swift` matches the one that worked in step 2.6, then run the app again. You can also paste the address into the box on the About tab. |
| A trust shows "Performance data isn't available" | The first GitHub job hasn't finished yet, or the address is wrong. |
| A trust says NHS England doesn't publish figures for it | That's expected for GP practices, and for trusts without A&E, cancer or planned care services, such as mental health trusts. |
| `xcodegen: command not found` | Homebrew's "Next steps" commands in step 3.1 weren't run. Close Terminal, open it again and retry. If it still fails, run the "Next steps" commands again. |
| Red errors when building | Send me the error messages. |
| A signing error mentioning the bundle identifier | Change the Bundle Identifier in step 3.5 to something more unusual. |
