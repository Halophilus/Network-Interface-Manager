%% network_manager.app / Application resource file
%% Ben Henshaw / 2026 / Data Ductus, Inc.
%%
%% OTP specification for how the network_manager application is structured
{application, network_manager_application,
    %% Human-readable application description
    [{description, "An Erlang application that manages CRUD operations on network devices, identified by a alphanumeric name and containing an IP ({A.B.C.D} where A,B,C,D are between 0 and 255) and a status (`up`, `down`, or `unknown`)"},
     %% A simple version number, usually referenced for code changes
     {vsn, "1.0"},
     %% A list of all of the custom modules used by the program
     {modules, [network_manager_application_app, alarm_handler, interface_supervisor, network_interface_manager, rpc_receiver, table_handler]},
     %% The alarm handler has a registered name to simplify adding it as an event handler to the
     %% interface manager in the event of supervised restarts
     {registered, [alarm_manager]},
     %% All applications that must be started before this one
     %% By default, these include kernel and stdlib
     {applications, [kernel, stdlib]},
     %% Specifies the application callback module and a start argument
     {mod, {network_manager_application_app, []}}]}. 