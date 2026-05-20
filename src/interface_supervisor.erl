%% interface_supervisor.erl / supervisor Callback Module for Interface CRUD
%% Ben Henshaw, 2026, Data Ductus, Inc.
%%
%% OTP supervisor for the Alarm Handler and the Interface Manager
%% Upon failure of any one child process, both children are restarted. 
-module(interface_supervisor).
-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    SupFlags = #{
        %% gen_event and gen_server components are interdependent on an interface count
        %% Must be restarted at the same time
        strategy => one_for_all,
        %% If it fails more than 5 times in 10 seconds, crash the program
        intensity => 5,
        period => 10
    },

    %% Child processes are started in the order of their assignment, where each process is given a map entry within ChildSpecs
    ChildSpecs = [
        #{
            %% Alarm handler has to be started first so it can be registered as an event handler for the interface
            id => alarm_manager,                        %% Supe's identifier for that child spec, must be unique
            start => {alarm_handler, start_link, []},   %% How to start the child, {Module, Function, Args}
            restart => permanent,                       %% When the child should be restarted after shutdown
            shutdown => infinity,                       %% How long or in what way the supe should wait for the child to stop
            type => worker,                             %% Either worker or supervisor
            modules => dynamic                          %% Callback modules, gen_event managers can have handler modules added,
                                                        %%  removed, or swapped at runtime, so its effective module set is not fixed
                                                        %%  as the set of callback modules relevant to this child's behavior is not fixed
        },
        #{
            %% Once the alarm_manager process has started, it can be registered as an event handler with the network_interface_manager gen_server
            id => network_interface_manager,
            start => {network_interface_manager, start_link, [alarm_manager]}, %% By registering the alarm_manager process as an atom, it can be referenced
                                                                               %% without knowing the PID of the process at start-time
            restart => permanent,
            shutdown => infinity,
            type => worker,
            modules => [network_interface_manager]      %% gen_server's behavior is based only on that implementation's callback module and isn't handled elsewhere
        }

    ],

    {ok, {SupFlags, ChildSpecs}}.
