%% network_manager_app.erl / Application Callback Module
%% Ben Henshaw, 2026, Data Ductus, Inc.
%%
%% OTP entrypoint for stopping and starting the application as a unit
-module(network_manager_application_app).
-behavior(application). 

-export([start/2, stop/1]). 

start(_Type, _Args) ->
    interface_supervisor:start_link().

stop(_State) ->
    ok. 