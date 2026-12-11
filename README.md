# Keep

Keep is a third-person castle-defense roguelite. Choose a class, fight with a four-slot skill bar, and keep the king alive through ten waves at Crown Terrace.

## Requirements

- Godot 4.7. The standard editor is enough to run this GDScript project. Setup was verified on macOS with Godot 4.7.2. [Godot 4.7.2 downloads](https://godotengine.org/download/archive/4.7.2-stable/)
- A keyboard and mouse. The project uses Godot's Compatibility renderer and includes its game assets.
- Git if you're cloning the repository.

## Get started

Use your local copy of the project, or clone it from GitHub.

```sh
git clone https://github.com/calebmchenry/keep.git
cd keep
```

1. Open Godot's Project Manager and choose **Import**. Select `project.godot` in the repository root.
2. Open the project and let Godot finish importing the assets. Press **F5** to run it from the title screen.
3. Choose **Defend the Keep**, then select **Warrior** for melee, **Ranger** for archery, or **Caster** for magic.

With `godot` on your `PATH`, you can also import and launch from the repository root.

```sh
godot --headless --path . --editor --import
godot --path .
```

### Windows

1. If you need a local copy, install Git for Windows and run the clone commands above in PowerShell.
2. Download and extract the standard Godot 4.7.2 Windows ZIP. Choose **x86_64** for a 64-bit Intel or AMD PC, or **arm64** for a Windows on Arm PC. [Godot 4.7.2 downloads](https://godotengine.org/download/archive/4.7.2-stable/)
3. Open the Godot editor `.exe`. In Project Manager, choose **Import** and select `project.godot` in your `keep` folder. Wait for the assets to finish importing, then press **F5**.

## How to play

- The first wave starts automatically after a countdown. Protect the king with the castle's defenders. Clear all ten waves to win. If the king dies, the run ends.
- Use **1** for your starting attack. Earn gold from kills and spend it at the **Skill Vendor** to unlock slots **2–4**. Your gold and learned skills carry through player respawns during the run.
- Between waves, shop and prepare, then approach the **Healer** and press **F** to start the next countdown.
- When a **Revival Ward** appears, pick it up before it expires to revive fallen defenders.

### Controls

| Input | Action |
| --- | --- |
| W / A / S / D | Move and strafe |
| Space | Jump |
| Shift / Ctrl | Hold to sprint / walk |
| V | Dodge roll |
| Left-click / Tab | Select an enemy / cycle targets |
| Hold left mouse and drag | Orbit the camera |
| Hold right mouse and drag | Turn your character with the camera |
| 1–4 | Use a skill. For ground-targeted skills, hold the key, aim with the cursor, and release to cast. |
| F | Interact with a nearby NPC |
| Esc | Pause or close the skill shop |

## Build a standalone game

1. In Godot, open **Editor → Manage Export Templates** and install the templates that match your editor version.
2. Open **Project → Export**, click **Add…**, and create a preset for your target platform, such as **Windows Desktop** or **macOS**. Configure the preset and any platform-specific requirements shown by Godot.
3. Select your preset and click **Export Project** to create a playable build. [Godot 4.7 export guide](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_projects.html)

## Private co-op

Choose **Private Co-op** from the title screen to host and play with up to four friends. Join using the host's LAN or Tailscale IPv4 address and UDP port 7000. Everyone chooses a class, and the host starts when two to five players are in the lobby and everyone is ready. **Defend the Keep** opens the offline campaign.

See the [co-op setup guide](docs/coop-playtest.md) and [Sprint 001 verification record](docs/sprints/SPRINT-001.md).
