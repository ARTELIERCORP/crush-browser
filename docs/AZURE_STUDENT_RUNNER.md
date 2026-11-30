# Using an Azure Student VM as a Self-Hosted GitHub Runner

Standard GitHub-hosted `windows-latest` runners have **4 vCPUs / 16 GB RAM** and a **6-hour job limit**, so a completely cold full C++/Rust Firefox compile can time out before `sccache` warms up.

With the **GitHub Student Developer Pack** (**\$100 in Azure credits** for students 18+), you can spin up a temporary 8–16 vCPU Windows VM in Azure to compile **Crush Browser** cleanly in under ~90 minutes and keep a warm persistent `sccache` + toolchain cache.

## 1. Create the Azure Windows VM
1. Sign in to the [Azure Portal](https://portal.azure.com) using your **Azure for Students** subscription.
2. Create a **Virtual Machine**:
   - **Image:** Windows 11 Pro (or Windows Server 2022 Datacenter) x64
   - **Size:** `Standard_D8s_v5` (8 vCPUs, 32 GB RAM) or `Standard_D16s_v5` (16 vCPUs, 64 GB RAM) — shut down / deallocate the VM whenever you aren't building so credits last for months!
   - **OS Disk:** at least **128 GB SSD** (Premium SSD or Standard SSD), or attach a 128 GB temporary/data disk at `D:\` for builds.

## 2. Install Visual Studio C++ Build Tools
Inside the VM, install **Visual Studio 2022 Build Tools** (or Community) with:
- Workload: **Desktop development with C++**
- Individual components: **Windows 11 SDK (10.0.22621+)** and **MSVC v143 - VS 2022 C++ x64/x86 build tools**

## 3. Register the VM as a GitHub Actions Runner
1. On GitHub, open your repo -> **Settings -> Actions -> Runners -> New self-hosted runner -> Windows -> x64** and copy the registration token.
2. In an **Administrator PowerShell** inside the Azure VM:
   ```powershell
   git clone https://github.com/ARTELIERCORP/crush-browser.git C:\crush-setup
   cd C:\crush-setup
   .\scripts\setup-azure-runner.ps1 `
     -RepoUrl "https://github.com/ARTELIERCORP/crush-browser" `
     -RunnerToken "<PASTE_TOKEN_HERE>"
   ```
3. Start the runner:
   ```powershell
   C:\crush-runner\actions-runner\run.cmd
   ```

## 4. Trigger the Release Build
In GitHub Actions -> **Build Crush Browser (Windows x64)** -> **Run workflow**:
- **Runner environment:** `self-hosted`
- **Build profile:** `configs/mozconfig.release` (enables ThinLTO on high-RAM VMs)
- **Optional release tag:** e.g. `v0.1.0`

When the build finishes and uploads your `.installer.exe` + portable `.zip`, **Stop (deallocate)** the Azure VM in the Azure Portal so you aren't billed compute hours while idle.
