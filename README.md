# Network Interface Manager

Network Interface Manager is a small Erlang/OTP application that manages network interface state in memory, emits structured lifecycle events, persists state across restarts, and exposes a thin JSON-RPC request boundary.

The project is designed to demonstrate practical OTP application structure using:

- `application`
- `supervisor`
- `gen_server`
- `gen_event`
- ETS
- Lux

## Overview

The application maintains a collection of network interfaces identified by name. Each interface stores:

- `name`
- `ip`
- `status`

Supported status values are:

- `up`
- `down`
- `unknown`

The system supports:

- interface creation
- lookup and listing
- IP updates
- name updates
- status updates
- deletion
- IP-based ping lookup
- ETS-backed persistence
- JSON-RPC request dispatch

## Architecture

The runtime is built as a small OTP supervision tree.

### Application

- `network_manager_application_app`
  - OTP application callback module
  - starts the top-level supervisor

### Supervisor

- `interface_supervisor`
  - supervises the core runtime processes
  - uses a `one_for_all` restart strategy

### State Owner

- `network_interface_manager`
  - `gen_server`
  - registered locally as `network_manager`
  - owns the ETS table
  - implements the main CRUD and lookup API

### Event Subsystem

- `alarm_handler`
  - starts a named `gen_event` manager registered as `alarm_manager`
  - receives notifications from the interface manager
  - logs state transitions and tracks derived interface count

### Persistence

- `table_handler`
  - restores ETS data from disk on startup
  - writes ETS backups on shutdown

### Request Boundary

- `rpc_receiver`
  - reads JSON-RPC request files
  - validates and dispatches requests to the running interface manager

## Requirements

- Erlang/OTP 27 or newer
- `make`
- `lux` for running integration tests

OTP 27+ is required because the project uses the standard OTP `json` module.

## Build

```sh
make build
```

This compiles source modules into `ebin/` and places the application resource file in the same directory.

## Run

### Start an Erlang shell

```sh
make shell
```

Then start the application manually:

```erlang
application:start(network_manager_application).
logger:set_primary_config(level, info).
```

### Build and start in one step

```sh
make run
```

## Stop

```erlang
application:stop(network_manager_application).
```

## Direct API

Once the application is running, the interface manager can be addressed by its registered name, `network_manager`.

### Create interfaces

```erlang
network_interface_manager:generate_interface(network_manager, "eth0", "192.168.1.10").
network_interface_manager:generate_interface_up(network_manager, "eth1", "10.0.0.1").
network_interface_manager:generate_interface_down(network_manager, "eth2", "172.16.0.5").
```

### Retrieve and list

```erlang
network_interface_manager:get_interface(network_manager, "eth0").
network_interface_manager:print_interfaces(network_manager).
```

### Update

```erlang
network_interface_manager:edit_ip(network_manager, "eth0", "192.168.1.20").
network_interface_manager:edit_name(network_manager, "eth0", "wan0").
network_interface_manager:set_up(network_manager, "wan0").
network_interface_manager:set_down(network_manager, "wan0").
network_interface_manager:set_unknown(network_manager, "wan0").
```

### Delete

```erlang
network_interface_manager:delete_interface(network_manager, "wan0").
```

### Ping by IP

```erlang
network_interface_manager:ping_ip(network_manager, "10.0.0.1").
```

### Query the event handler

```erlang
gen_event:call(alarm_manager, alarm_handler, {query}).
```

## JSON-RPC

`rpc_receiver` is a utility boundary module rather than a supervised runtime process. It reads a JSON-RPC request from a file, validates it, and dispatches it to the running interface manager.

Example request:

```json
{
  "jsonrpc": "2.0",
  "method": "generate",
  "params": {
    "name": "eth0",
    "ip": "192.168.1.10",
    "status": "up"
  },
  "id": 1
}
```

Example invocation:

```erlang
rpc_receiver:handle_request("requests/generate.json", network_manager).
```

Supported methods:

- `generate`
- `update_ip`
- `update_name`
- `update_status`
- `delete`
- `get`
- `list`
- `ping`

## Persistence

Interface state is stored in ETS while the application is running and backed up to disk on shutdown.

On startup:

- the application checks for a prior ETS backup
- if a backup exists, it restores the table
- otherwise, it creates a new in-memory ETS table

On shutdown:

- the ETS table is written to disk as `backup_table.ets`

The backup path is derived from the OTP application `priv/` directory.

## Testing

Run the integration tests with:

```sh
make test
```

The Lux suite covers:

- direct API interaction
- JSON-RPC dispatch behavior

## Project Structure

```text
src/
  alarm_handler.erl
  interface_supervisor.erl
  network_interface_manager.erl
  network_manager_application.app.src
  network_manager_application_app.erl
  rpc_receiver.erl
  table_handler.erl

ebin/
  *.beam
  network_manager_application.app

lux/
  network-manager-direct.lux
  network-manager-jsonrpc.lux
```

## Make Targets

```sh
make build
make clean
make shell
make run
make test
```

## Notes

This project is intentionally small in scope and optimized for clarity over completeness. It is best read as an OTP learning project that demonstrates process ownership, supervision, event notification, request validation, and persistence boundaries in a single application.

## License

Add your preferred license here.
