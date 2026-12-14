markdown
# KRIMINESA-OS – Creator, Developer & SysAdmin Verification

Official repository and cryptographic identity proof for **kriminesa** (`kriminesa-at`) — **Developer, Creator & System Administrator (Google Cloud / GCP & VMware)** and creator of **KRIMINESA-OS / Kriminesa File System (KFS)** (`kfs-admin`).

## Official Accounts & Profiles

* **Codeberg:(`kriminesa`):** `[https://codeberg.org/KRIMINESA]`
* **GitHub (`kriminesa-at`):** `[https://github.com/KRIMINESA-at/]`
* **Twitch:** [twitch.tv/kriminesa](https://www.twitch.tv/kriminesa)
* **Steam:** [steamcommunity.com/id/iadmin](https://steamcommunity.com/id/iadmin)
* **Battle.net:** `KRIMINESA #2897`
* **Discogs:** [discogs.com/de/user/KRIMINESA](https://www.discogs.com/de/user/KRIMINESA)
* **HOYOLAB:** [hoyolab.com/accountCenter/postList?id=236686246](https://www.hoyolab.com/accountCenter/postList?id=236686246)
* **SKPORT:**  [skport.com/profile?id=3310403104550](https://www.skport.com/profile?id=3310403104550)
* 
> **Account Notice:** The GitHub handle `github.com/kriminesa` is **not** under my authority. Only accounts listed above and signed with the key below are official.

## Public Key Fingerprint (SSH Ed25519)


SHA256:C/zEpTDCzEh1TleXe0nrM9gB9WFc8jNa0znnt/puTuM kriminesa@KRIMINESA-OS



powershell
# 1. Create a temporary allowed_signers file
"kriminesa \$((Get-Content id_ed25519.pub).Trim())" | Set-Content -Encoding ascii allowed_signers

# 2. Verify the signature
cmd /c "ssh-keygen -Y verify -f allowed_signers -I kriminesa -n file -s CREATOR_PROOF.txt.sig < CREATOR_PROOF.txt"
cmd /c "ssh-keygen -Y verify -f allowed_signers -I kriminesa -n file -s README.md.sig < README.md"




bash
# 1. Create a temporary allowed_signers file
echo "kriminesa \$(cat id_ed25519.pub)" > allowed_signers

# 2. Verify the signature
ssh-keygen -Y verify -f allowed_signers -I kriminesa -n file -s CREATOR_PROOF.txt.sig < CREATOR_PROOF.txt
ssh-keygen -Y verify -f allowed_signers -I kriminesa -n file -s README.md.sig < README.md




If the verification succeeds, the terminal will output:
Good "file" signature for kriminesa with ED25519 key SHA256:C/zEpTDCzEh1TleXe0nrM9gB9WFc8jNa0znnt/puTuM
