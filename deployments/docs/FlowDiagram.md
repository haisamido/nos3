# NOS3 Data Flow Diagram

```mermaid
flowchart TB
    subgraph External["External Access"]
        User["👤 User/Browser"]
    end

    subgraph GroundSoftware["Ground Software"]
        YAMCS["nos3-gsw<br/>(YAMCS)<br/>:8090, :5012"]
        OpenMCT["nos3-openmct<br/>:9000, :8080"]
    end

    subgraph FlightSoftware["Flight Software"]
        FSW["nos3-fsw<br/>(cFS Flight Software)"]
        OnAir["nos3-onair<br/>(On-Air Launch)"]
    end

    subgraph SimulationCore["Simulation Core"]
        FortyTwo["nos3-fortytwo<br/>(42 Simulator)<br/>:30090"]
        NosEngine["nos3-nos-engine-server<br/>:12000, :12001"]
        Time["nos3-time<br/>(Time Driver)"]
        Truth42["nos3-truth42sim"]
    end

    subgraph Terminals["Terminals & Bridges"]
        Terminal["nos3-nos-terminal<br/>(STDIO Terminal)"]
        UDPTerminal["nos3-nos-udp-terminal<br/>(UDP Terminal)"]
        SimBridge["nos3-nos-sim-bridge<br/>(Command Bus Bridge)"]
    end

    subgraph SensorSimulators["Sensor Simulators"]
        CSS["nos3-css-sim<br/>(Coarse Sun Sensor)"]
        FSS["nos3-fss-sim<br/>(Fine Sun Sensor)"]
        GPS["nos3-gps-sim"]
        IMU["nos3-imu-sim"]
        MAG["nos3-mag-sim<br/>(Magnetometer)"]
        StarTrk["nos3-startrk-sim<br/>(Star Tracker)"]
        CAM["nos3-camsim<br/>(Camera)"]
    end

    subgraph ActuatorSimulators["Actuator Simulators"]
        RW0["nos3-rw-sim0<br/>(Reaction Wheel 0)"]
        RW1["nos3-rw-sim1<br/>(Reaction Wheel 1)"]
        RW2["nos3-rw-sim2<br/>(Reaction Wheel 2)"]
        Thruster["nos3-thruster-sim"]
        Torquer["nos3-torquer-sim"]
    end

    subgraph OtherSims["Other Simulators"]
        EPS["nos3-eps-sim<br/>(Power System)"]
        Sample["nos3-sample-sim"]
        Radio["nos3-radio-sim<br/>(Radio)"]
        Crypto["nos3-cryptolib<br/>(CryptoLib standalone)"]
    end

    %% User Access
    User -->|":8090 YAMCS Web"| YAMCS
    User -->|":9000/:8080 OpenMCT"| OpenMCT
    User -->|":30090 42 VNC"| FortyTwo

    %% Ground to Flight Communication
    OpenMCT -->|"Telemetry API"| YAMCS
    YAMCS <-->|"UDP 6010 / 6011"| Crypto
    Crypto <-->|"TCP 8010 / 8011"| Radio
    Radio <-->|"UDP 5010 / 5011"| FSW

    %% Core Dependencies
    FSW -->|"depends_on"| FortyTwo
    FSW -->|"depends_on"| NosEngine
    Time -->|"depends_on"| NosEngine
    Truth42 -->|"depends_on"| NosEngine

    %% NOS Engine as central hub
    NosEngine <-->|"Time Sync"| Time
    NosEngine <-->|"Simulation Bus"| FSW
    NosEngine <-->|"42 Data"| Truth42

    %% 42 Simulator provides environment data
    FortyTwo -->|"Spacecraft State<br/>(Position, Attitude)"| Truth42
    FortyTwo -->|"Sun Vector"| CSS
    FortyTwo -->|"Sun Vector"| FSS
    FortyTwo -->|"Orbit/Position"| GPS
    FortyTwo -->|"Angular Rates"| IMU
    FortyTwo -->|"Magnetic Field"| MAG
    FortyTwo -->|"Star Field"| StarTrk
    FortyTwo -->|"Scene Data"| CAM
    FortyTwo -->|"Solar Power"| EPS

    %% Sensor data to FSW
    CSS -->|"Sensor Data"| FSW
    FSS -->|"Sensor Data"| FSW
    GPS -->|"Sensor Data"| FSW
    IMU -->|"Sensor Data"| FSW
    MAG -->|"Sensor Data"| FSW
    StarTrk -->|"Sensor Data"| FSW
    CAM -->|"Sensor Data"| FSW
    EPS -->|"Power Status"| FSW
    Sample -->|"Sample Data"| FSW

    %% FSW commands to actuators
    FSW -->|"Wheel Commands"| RW0
    FSW -->|"Wheel Commands"| RW1
    FSW -->|"Wheel Commands"| RW2
    FSW -->|"Thrust Commands"| Thruster
    FSW -->|"Torque Commands"| Torquer

    %% Actuator feedback to 42
    RW0 -->|"Torque Applied"| FortyTwo
    RW1 -->|"Torque Applied"| FortyTwo
    RW2 -->|"Torque Applied"| FortyTwo
    Thruster -->|"Thrust Applied"| FortyTwo
    Torquer -->|"Torque Applied"| FortyTwo

    %% Terminals
    SimBridge <-->|"Command Bus"| FSW
    Terminal <-->|"Debug I/O"| NosEngine
    UDPTerminal <-->|"UDP Debug"| NosEngine

    %% Styling
    classDef ground fill:#4a90d9,stroke:#2c5282,color:#fff
    classDef flight fill:#48bb78,stroke:#276749,color:#fff
    classDef simcore fill:#ed8936,stroke:#c05621,color:#fff
    classDef sensor fill:#9f7aea,stroke:#6b46c1,color:#fff
    classDef actuator fill:#f56565,stroke:#c53030,color:#fff
    classDef terminal fill:#718096,stroke:#4a5568,color:#fff
    classDef other fill:#38b2ac,stroke:#285e61,color:#fff
    classDef external fill:#ecc94b,stroke:#b7791f,color:#000

    class YAMCS,OpenMCT ground
    class FSW,OnAir flight
    class FortyTwo,NosEngine,Time,Truth42 simcore
    class CSS,FSS,GPS,IMU,MAG,StarTrk,CAM sensor
    class RW0,RW1,RW2,Thruster,Torquer actuator
    class Terminal,UDPTerminal,SimBridge terminal
    class EPS,Sample,Radio,Crypto other
    class User external
```

## NOS3 Architecture Overview

The diagram shows the **NASA Operational Simulator for Small Satellites (NOS3)** system with these key data flows:

### Core Components

| Component | Purpose | Ports |
|-----------|---------|-------|
| **nos3-fortytwo** | 42 Spacecraft Dynamics Simulator | :30090 (VNC) |
| **nos3-nos-engine-server** | Central simulation bus | :12000, :12001 |
| **nos3-fsw** | cFS Flight Software | - |
| **nos3-gsw (YAMCS)** | Ground Software/Mission Control | :8090, :5012 |
| **nos3-openmct** | Web-based telemetry visualization | :9000, :8080 |

### Data Flow Patterns

1. **Environment → Sensors**: 42 Simulator provides spacecraft state data (sun vectors, magnetic field, star field, etc.) to sensor simulators

2. **Sensors → FSW**: Sensor simulators send telemetry to the Flight Software

3. **FSW → Actuators**: Flight Software sends commands to reaction wheels, thrusters, and torquers

4. **Actuators → Environment**: Actuator responses feed back to 42 Simulator to update spacecraft dynamics

5. **FSW ↔ Ground**: the radio simulator and CryptoLib (two containers) carry commands and telemetry between flight and ground software

### Networks

All services connect to both Docker networks:
- **nos3-core**: Core infrastructure network
- **nos3-sc01**: Spacecraft 01 network

### Service Dependencies

```mermaid
flowchart LR
    subgraph StartupOrder["Startup Order"]
        NE["nos-engine-server"] --> FSW["nos3-fsw"]
        FT["nos3-fortytwo"] --> FSW
        FSW --> Sims["Sensor/Actuator Sims"]
        FT --> Radio["nos3-radio-sim"]
        FSW --> Radio
        Radio --> Crypto["nos3-cryptolib"]
        YAMCS["nos3-gsw"] --> Crypto
        YAMCS --> OpenMCT["nos3-openmct"]
        FSW --> OnAir["nos3-onair"]
    end
```

### Configuration Flow

How `task docker:up` (and `docker:doitall`) turns `scripts/env.sh` values into the configuration the
containers use. Its steps run in this order: `submodule-update`, `env:generate`, `docker:build`,
`config-nos3-mission`, `nos3:config`, `set-permissions`, then `compose up`.

```mermaid
flowchart LR
    subgraph EnvSh["deployments/scripts/env.sh"]
        T0["SIM_T0_DATETIME = now<br/>TIME_OFFSET_SECONDS = +30<br/>J2000_REFERENCE_DATETIME<br/>(or START_TIME=&lt;J2000 s&gt; from the CLI)"]
        SW["GSW_SOFTWARE = yamcs<br/>FSW_SOFTWARE = cfs"]
        SC["NOS3_SC_CFG_FILE =<br/>../cfg/spacecraft/sc-research-config.xml"]
    end

    EnvFile["deployments/.env<br/>START_TIME = T0 + offset - J2000, in seconds<br/>GSW_SOFTWARE, FSW_SOFTWARE, NOS3_SC_CFG_FILE"]

    subgraph Mission["cfg/nos3-mission.xml, edited in place by sed"]
        X1["start-time"]
        X2["gsw and fsw<br/>pick cfg/build build and launch scripts,<br/>not used by the containers"]
        X3["sc-1-cfg = spacecraft/sc-research-config.xml"]
    end

    ScCfg["cfg/spacecraft/sc-research-config.xml<br/>enable flags per app and component"]

    subgraph Build["cfg/build/, generated by nos3:config"]
        B1["nos3_defs/cpu1_cfe_es_startup.scr<br/>enabled apps"]
        B2["InOut/<br/>42 config, IPC on or off"]
        B3["sims/nos3-simulator.xml, sim active flags<br/>sims/nos_engine_server_config.json"]
    end

    subgraph Containers["Containers, read-only bind mounts"]
        C1["nos3-fsw<br/>cf/cfe_es_startup.scr"]
        C2["nos3-fortytwo<br/>NOS3InOut/"]
        C3["sims, nos-engine-server, onair"]
    end

    T0 -->|"task env:generate"| EnvFile
    SW -->|"task env:generate"| EnvFile
    SC -->|"task env:generate"| EnvFile
    EnvFile -->|"task config-nos3-mission"| X1
    EnvFile -->|"task config-nos3-mission"| X2
    EnvFile -->|"task config-nos3-mission"| X3
    X3 -.->|"selects"| ScCfg
    X1 -->|"task nos3:config: 42 start date and time"| B2
    X1 -->|"task nos3:config: sims absolute-start-time"| B3
    ScCfg -->|"enable flags, configure.py"| B1
    ScCfg -->|"enable flags, configure.py"| B2
    ScCfg -->|"enable flags, configure.py"| B3
    B1 --> C1
    B2 --> C2
    B3 --> C3
```

- `cfg/nos3-mission.xml` is the only upstream file the tasks edit, and only these four values. It shows
  as modified after every `docker:up`; don't commit it (`git restore cfg/nos3-mission.xml`).
- `<start-time>` changes on every run: now + 30 s, in J2000 seconds. To pin it, pass J2000 seconds on
  the CLI, e.g. `task docker:doitall START_TIME=814254200` (fraction truncated, no +30 s offset);
  `scripts/test.sh` converts an ISO 8601 `START_DATETIME` to this value.
- `nos3:config` runs upstream `config.sh` as `bash ./scripts/cfg/config.sh`: its `#!/bin/bash -i` shebang
  otherwise grabs the terminal and a calling script is stopped by SIGTTIN (exit 149).
- `<sc-1-cfg>` comes from `NOS3_SC_CFG_FILE` (relative to `deployments/`; written relative to `cfg/`).
  `env.sh` sets upstream's default (`sc-mission-config.xml`) first; uncomment the line after it to
  override (e.g. `sc-research-config.xml`), then `task docker:doitall`.
- The containers see only `cfg/build/`, through read-only mounts; the image's own copies are not used.
- `config.sh` also runs `declare_cosmos_target.py`, `configure_cosmos_target.py` and
  `configure_test_runner.py` on the same `nos3-mission.xml` (not shown; the YAMCS stack does not use
  their output). Upstream's `make config SC1_CFG=...` override reaches only `configure.py`, which is why
  the task sets `<sc-1-cfg>` in the file instead.

### Sensor Simulators

| Simulator | Description |
|-----------|-------------|
| **nos3-css-sim** | Coarse Sun Sensor |
| **nos3-fss-sim** | Fine Sun Sensor |
| **nos3-gps-sim** | GPS Receiver |
| **nos3-imu-sim** | Inertial Measurement Unit |
| **nos3-mag-sim** | Magnetometer |
| **nos3-startrk-sim** | Star Tracker |
| **nos3-camsim** | Camera |

### Actuator Simulators

| Simulator | Description |
|-----------|-------------|
| **nos3-rw-sim0/1/2** | Reaction Wheels (3-axis control) |
| **nos3-thruster-sim** | Thruster |
| **nos3-torquer-sim** | Magnetic Torquer |

### Other Simulators

| Simulator | Description |
|-----------|-------------|
| **nos3-eps-sim** | Electrical Power System |
| **nos3-sample-sim** | Sample/Payload Simulator |
| **nos3-radio-sim** | Radio (TCP 8010/8011 to cryptolib, 42 CommLink on 4286) |
| **nos3-cryptolib** | CryptoLib standalone (UDP 6010/6011 to YAMCS) |
| **nos3-time** | Time synchronization driver |
| **nos3-truth42sim** | Ground truth from 42 |
