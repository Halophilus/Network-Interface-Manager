%% alarm_handler.erl / gen_event Callback Module for Interface CRUD
%% Ben Henshaw, 2026, Data Ductus, Inc.
%%
%% Handles logging of Interface CRUD events
-module(alarm_handler). 
-behavior(gen_event).

-export([start_link/0, init/1, handle_event/2, handle_call/2, handle_info/2, terminate/2, code_change/3]).

start_link() ->
    gen_event:start_link({local, alarm_manager}). 

init([]) ->
    {ok, #{count => 0, active_alarms => #{}}}.

%% OTP alarm_handler behavior
set_alarm(Name, Status, State = #{active_alarms := ActiveAlarms}) ->
    case maps:find(Name, ActiveAlarms) of
        {ok, Alarm} -> {already_exists, Name, State};
        error ->
            {ok, Name, State#{active_alarms => ActiveAlarms#{Name => Status}}}
        end.

clear_alarm(Name, State = #{active_alarms := ActiveAlarms}) ->
    case maps:find(Name, ActiveAlarms) of
    {ok, Alarm} -> {already_exists, State#{}};
        error -> 
            {ok, State#{active_alarms => ActiveAlarms#{Name => Status}}}
        end.

%% Interface creation
handle_event({create_interface, Result, {Name, Ip, Status}}, State = #{count := Count}) ->
    %% Raise an alarm if the status is anything but up
    case Status of 
        up -> ok;
        Status -> set_alarm(Name, Status)
    end
    case Result of
        %% Success
        %% {create_interface, ok, {Name, Ip, Status}}
        ok ->
            logger:info("[Create Interface] ~p, IP: ~p, Status: ~p", [Name, Ip, Status]),
            {ok, State#{count := Count + 1}};
        %% Error (malformed IP)
        %% {create_interface, error, {Name, Ip, Status}}
        error ->
            logger:error("[Create Interface] ~p failed due to malformed IP (IP: ~p)", [Name, Ip]),
            {ok, State};
        %% Interface already exists
        %% {create_interface, already_exists, {Name, Ip, Status}}
        already_exists ->
            logger:warning("[Create Interface] ~p already exists", [Name]),
            {ok, State};
        %% Unknown message
        Msg ->
            logger:warning("[Create Interface] Unknown operation ~p", [Msg]),
            {ok, State}
    end;

%% Updating interface count, used at gen_server_init for state persistence
handle_event({table_size, {Count}}, State) ->
    logger:info("[Init] ~p interfaces loaded", [Count]),
    NewState = State#{count := Count},
    {ok, NewState};
%% Interface update
handle_event({update, {Category, Success, Content}}, State) ->
    case Category of
        %% IP
        %% {update, {ip, Success, {Name, OldIp, Ip}}}
        ip ->
            {Name, OldIp, Ip} = Content,
            case Success of
                ok ->
                    logger:info("[IP Update] ~p: ~p -> ~p", [Name, OldIp, Ip]);
                _ ->
                    logger:error("[IP Update] ~p: ~p -/> ~p", [Name, OldIp, Ip])
            end;
        %% Name
        %% {update, {name, Success, {Oldname, Name}}} 
        name ->
            {OldName, Name} = Content,
            case Success of
                ok ->
                    logger:info("[Name Update] ~p -> ~p", [OldName, Name]);
                _ ->
                    logger:error("[Name Update] ~p -/> ~p", [OldName, Name])
            end;
        %% Status
        %% {update, {status, Success, {Name, OldStatus, Status}}}
        status ->
            {Name, OldStatus, Status} = Content,
            case Success of
                ok ->
                    logger:info("[Status Update] ~p: ~p -> ~p", [Name, OldStatus, Status]);
                _ ->
                    logger:error("[Status Update] ~p: ~p -/> ~p", [Name, OldStatus, Status])
            end;
        Msg ->
            logger:warning("[Update] Unknown update category ~p", [Msg])
    end,
    {ok, State};

%% Interface deletion
handle_event({delete, {Name}}, State = #{count := Count}) ->
    logger:info("[Delete] ~p deleted", [Name]),
    {ok, State#{count := Count - 1}};

%% Interface not found
handle_event({not_found, {Category, Name}}, State) ->
    case Category of
        %% IP
        %% {not_found, {ip, Name}}
        ip ->
            logger:error("[IP Update] ~p does not exist", [Name]);
        %% Name
        %% {not_found, {name, Name}}
        name ->
            logger:error("[Name Update] ~p does not exist", [Name]);
        %% Status
        %% {not_found, {status, Name}}
        status ->
            logger:error("[Status Update] ~p does not exist", [Name]);
        %% Deletion
        %% {not_found, {delete, Name}}
        delete ->
            logger:error("[Delete] ~p does not exist", [Name]);
        %% Pinging an IP
        %% {not_found, {ping, Ip}}
        ping ->
            logger:error("[IP Ping] No interface associated with ~p", [Name])
    end,
    {ok, State};

%% Interface list requested
handle_event({list}, State) ->
    logger:info("[List] Interface list requested"),
    {ok, State};

%% Asynchronous events
handle_event({ping, {Ip, Name}}, State) ->
    logger:info("[IP Ping] ~p pinged at ~p!", [Ip, Name]),
    {ok, State};

%% Interface manager terminated
handle_event({terminate, {Result, Reason}}, State) ->
    case Result of 
        ok ->
            logger:info("[Terminate: ~p] ETS table backed up successfully", [Reason]);
        error ->
            logger:error("[Terminate: ~p] ETS table backup failed", [Reason])
    end,
    {ok, State}.             

%% Unknown messages
handle_info(Info, State) ->
    logger:info("[General] Unknown event received: ~p", [Info]),
    {ok, State}. 

%% Asynchronous, direct messages
handle_call({query}, State = #{count := Count}) ->
    logger:info("[Interface Request] ~p interfaces currently being tracked", [Count]),
    {ok, Count, State};
handle_call(Info, State) ->
    logger:info("[General Request] Unknown call received: ~p", [Info]),
    {ok, noreply, State}.

%% Termination
%% Low profile alarm handler doesn't require significant cleanup
terminate(_Reason, _State) ->
    ok. 

%% Code change
code_change(_OldVsn, State, _Extra) ->
    {ok, State}.