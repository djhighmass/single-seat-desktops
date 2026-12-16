# Setup

From a fresh Terminal app Linux, in the `droid` account (labwc; for wayfire run the installer as `sudo env SEAT_DESKTOP=wayfire ./10-install-wayfire-desktops.sh ...`):

```sh
sudo apt install -y git
git clone https://github.com/djhighmass/single-seat-desktops.git && cd single-seat-desktops
cd install
sudo ./00-create-users.sh alice bob          # the accounts you want
sudo ./10-install-wayfire-desktops.sh --host=droid --users=alice,bob
cd ..
sudo apps/install.sh google-chrome gh claude-code
```

Then, in each account:

1. Open Chrome and sign in to Google.
2. `gh auth login` (opens Chrome to sign in to GitHub).
3. `claude` (sign in to Anthropic when asked).

`install/README.md` has the details and switching; `apps/README.md` the apps.
