# Private co-op

## Start a game

Use the same Keep release on every computer. Extract the Windows ZIP and keep `Keep.exe` and `Keep.pck` together. On macOS, extract the universal app and open it. The local macOS package is ad-hoc signed. Distribution to other Macs still needs a clean-machine launch check.

1. Everyone opens **Private Co-op** from the title screen.
2. On the host computer, choose **Host**. The default port is UDP **7000**. On Windows, allow Keep through Windows Defender Firewall on the network profile you are using, or allow inbound UDP 7000 for Keep. On macOS, allow incoming connections for Keep if the firewall asks.
3. On the same network, give friends the host computer's LAN IPv4 address. Across homes, each friend signs in to their own Tailscale account and accepts a share of the host computer. Give them the host's Tailscale IPv4 address. [Tailscale private game hosting](https://tailscale.com/docs/use-cases/personal-or-at-home-use/share-private-game-server)
4. Guests enter that address and port and choose **Join by IP**. Each player chooses a class and marks **Ready**. The host starts the match once two to five players are ready.

Escape opens a local menu while the battle continues. Gold and skill unlocks belong to the player and carry through a respawn. The skill vendor closes when enemies begin spawning. Any living player in range can ask the healer to start the next wave. After a result, the host can return everyone to the lobby and start a fresh campaign.

## Verification

Record builds by revision, operating system, CPU architecture and archive checksum. Keep the pilot and exported campaign logs separate. See the [Sprint 001 execution record](sprints/SPRINT-001.md) for local automated evidence.

- For the two-home pilot, record ENet RTT, time from input to visible feedback and a host confirmation, and whether both players could steer and time a dodge. Observe an incoming strike that the host records as a dodge. Use the same sequence after any movement changes.
- For campaign acceptance, use five people with all three classes represented and both desktop platforms. Play ten waves to a shared victory and observe a skill purchase, healer advancement, a ward outcome and a respawn. Check defeat, guest departure, host loss, a full lobby, an in-progress join with a vacant seat, and another match in the same process. Keep evidence for LAN and Tailscale separately.
