%% network_interface_manager.erl / gen_server Callback Module for Interface CRUD
%% Ben Henshaw, 2026, Data Ductus, Inc.
%%
%% Updates internal state and notifies gen_event handler in response to interface
%% CRUD requests
-module(network_interface_manager).
-behavior(gen_server). 

%% gen_server behavior
-export([start_link/1, init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).
%% External API for testing
-export([generate_interface/3, generate_interface_up/3, generate_interface_down/3]). %% Creation
-export([get_interface/2]). %% Retrieval
-export([edit_ip/3, edit_name/3, set_up/2, set_down/2, set_unknown/2]). %% Updating
-export([delete_interface/2, print_interfaces/1, ping_ip/2]). %% Deletion/Interaction
-export([close_manager/1]). %% Lifecycle management

%% A record is syntactic sugar for a labeled tuple that binds values to atomic IDs
%%  In this case, an interface is a collection of data representing a name, IP, and a status,
%%  where status defaults to unknown when not deliberately assigned.
-record(interface, {name,
                    ip,
                    status=unknown}). 

%% Entry point for the program
%%  Creates an OTP-managed process that links itself to the caller
%%  The link subscribes the caller to the process, which notifies the caller if it dies
%%  and is used for process monitoring and maintenance. In a supervised process, the
%%  supervisor is responsible for calling this. This invokes the gen_server's init
%%  callback function and registers the process under the network_manager atom
start_link(EventMgr) -> gen_server:start_link({local, network_manager}, ?MODULE, [EventMgr], []). 

%% Init function
%%  Loads an interface from file (if present) or generates a new one in memory
%%  Notifies alarm handler to update internal interface count
init([EventMgr]) -> 
    {Tab, Count} = table_handler:load_tab(),            %% Load the table from file (if one exists)
    gen_event:add_handler(EventMgr, alarm_handler, []), %% Register the event handler
    gen_event:notify(EventMgr, {table_size, {Count}}),  %% Update the event handler's state
    process_flag(trap_exit, true),                      %% This is necessary for application:stop -> terminate/2 callback
    {ok, #{table => Tab, event_mgr => EventMgr}}.       %% Return state

%% External API
%% Create
generate_interface(Pid, Name, Ip) ->
    gen_server:call(Pid, {generate, Name, Ip, unknown}). 
generate_interface_up(Pid, Name, Ip) ->
    gen_server:call(Pid, {generate, Name, Ip, up}).
generate_interface_down(Pid, Name, Ip) ->
    gen_server:call(Pid, {generate, Name, Ip, down}). 

%% Update
edit_ip(Pid, Name, Ip) ->
    gen_server:call(Pid, {update_ip, Name, Ip}).
edit_name(Pid, Name, NewName) ->
    gen_server:call(Pid, {update_name, Name, NewName}).
set_up(Pid, Name) ->
    set_status(Pid, Name, up).
set_down(Pid, Name) ->
    set_status(Pid, Name, down).
set_unknown(Pid, Name) ->
    set_status(Pid, Name, unknown). 

%% Delete
delete_interface(Pid, Name) ->
    gen_server:call(Pid, {delete, Name}).

%% Interact
print_interfaces(Pid) ->
    gen_server:call(Pid, {list}).
ping_ip(Pid, Ip) ->
    case validate_ip(Ip) of
        {ok, Ip} -> gen_server:cast(Pid, {ping, Ip});
        {error, Reason} -> io:format("Ping request failed: ~p~n", [Reason])
    end.
get_interface(Pid, Name) ->
    gen_server:call(Pid, {get, Name}).

%% Sync callbacks
close_manager(Pid) ->
    gen_server:stop(Pid).

%% Interal helper functions
%% Internal gen_server:call to restrict interface creation to external API
set_status(Pid, Name, Status) ->
    gen_server:call(Pid, {update_status, Name, Status}).
 
 %% IP validation
 %% Guard enforces that IP is a string, tokenizes it around '.', then validates each octet
validate_ip(Ip) when is_list(Ip) ->
    case validate_octets(string:tokens(Ip, ".")) of
        {ok, _OctetList} -> {ok, Ip};
        ErrorMsg -> ErrorMsg
    end;
validate_ip(_) ->
    {error, {unknown}}. 

%% Recursively validates octets in an octet list
%% validate_octets/1: Entry point for function
%% Verifies that a list is being passed to it and initiates recursive function
validate_octets([OctA, OctB, OctC, OctD] = OctetList) ->
    try
        validate_octets(OctetList, [list_to_integer(OctA), list_to_integer(OctB), list_to_integer(OctC), list_to_integer(OctD)])
    catch
        error:Reason ->
            {error, {Reason, OctetList}}
    end;
validate_octets(OctetList) ->
    {error, {bad_ip, OctetList}}.

%% validate_octets/2: Internal recursive function for validating a list of octets
%% An octet can be any value between 0 and 255
validate_octets(OctetList, [Oct | Tail]) when Oct >= 0, Oct =< 255 ->
    validate_octets(OctetList, Tail);
%% If an octet is found that doesn't pass the above guards, automatically produce an error
validate_octets(_OctetList, [Oct | _Tail]) ->
    {error, {bad_octet, Oct}};
%% If the end of the list is reached without an error
validate_octets(OctetList, []) ->
    {ok, OctetList}.

%% Creates interface record after validating IP
make_interface(Name, Ip, Status) ->
    case validate_ip(Ip) of
        {ok, Ip} ->
            {ok, #interface{name=Name, ip=Ip, status = Status}};
        Msg ->
            Msg
     end.

%% Prints the table to console
print_table(Interfaces) ->
    %% Generate a list from the table
    try ets:tab2list(Interfaces) of
        InterfaceList ->
            PrintFun = fun(Element) ->
                case Element of
                    {Name, #interface{ip = Ip, status = Status}} ->
                        io:format("~p: ~n\t IP: ~p~n\t Status: ~p~n", [Name, Ip, Status]);
                    _ ->
                        io:format("Malformed table entry: ~p.~n", [Element])
                end
            end,
            lists:foreach(PrintFun, InterfaceList),
            ok
    catch
        error:Reason ->
            io:format("Error occurred in printing list: ~p~n", [Reason]),
            error
    end.

%% Handle call
%% Broadly handles ETS table updates and notifies event manager / alarm handler
%% Generating a new interface
%% {create_interface, Result, {Name, Ip, Status}}
handle_call({generate, Name, Ip, Status}, _From, #{table := Interfaces, event_mgr := EventMgr} = State) ->
    %% Table searched for matching Name
    case ets:lookup(Interfaces, Name) of
        %% No match is found
        [] ->
            %% Attempt to make an interface
            case make_interface(Name, Ip, Status) of
                %% IP is properly formed
                {ok, Interface} ->
                    %% Insert it into the into the table and notify the event manager
                    true = ets:insert(Interfaces, {Name, Interface}),
                    ok = gen_event:notify(EventMgr, {create_interface, ok, {Name, Ip, Status}}),
                    {reply, {ok, Interface}, State};
                %% IP is malformed
                Msg = {error, _} ->
                    ok = gen_event:notify(EventMgr, {create_interface, error, {Name, Ip, Status}}),
                    {reply, Msg, State}
                end;
        %% An interface is found 
        _ ->
            ok = gen_event:notify(EventMgr, {create_interface, already_exists, {Name, Ip, Status}}),
            {reply, {error, {already_exists, Name}}, State}
    end;
%% Updating the IP
%% {update, {ip, Success, {Name, OldIp, Ip}}}
handle_call({update_ip, Name, Ip}, _From, #{table := Interfaces, event_mgr := EventMgr} = State) ->
    case ets:lookup(Interfaces, Name) of
        %% Interface not found
        [] ->
            ok = gen_event:notify(EventMgr, {not_found, {ip, Name}}),
            {reply, {error, {doesnt_exist, Name}}, State};
        %% Interface isolated
        [{Name, #interface{name = Name, ip = OldIp, status = Status}}] ->
            %% IP formation is verified 
            case make_interface(Name, Ip, Status) of
                {ok, Interface} ->
                    %% New value is inserted, and per the rules of a set, the old one is replaced
                    true = ets:insert(Interfaces, {Name, Interface}),
                    ok = gen_event:notify(EventMgr, {update, {ip, ok, {Name, OldIp, Ip}}}),
                    {reply, {ok, Interface}, State};
                Msg = {error, _} ->
                    ok = gen_event:notify(EventMgr, {update, {ip, error, {Name, OldIp, Ip}}}),
                    {reply, Msg, State}
                end
    end;
%% Updating a name
%% {update, {name, Success, {OldName, Name}}}
handle_call({update_name, OldName, Name}, _From, #{table := Interfaces, event_mgr := EventMgr} = State) ->
    case ets:lookup(Interfaces, OldName) of
        [] ->
            ok = gen_event:notify(EventMgr, {not_found, {name, OldName}}),
            {reply, {error, doesnt_exist, OldName}, State};
        [{OldName, #interface{name = OldName, ip = Ip, status = Status}}] ->
            case make_interface(Name, Ip, Status) of
                {ok, RenamedInterface} ->
                    %% Insert the renamed interface
                    true = ets:insert(Interfaces, {Name, RenamedInterface}),
                    %% Delete the previous interface
                    true = ets:delete(Interfaces, OldName),
                    ok = gen_event:notify(EventMgr, {update, {name, ok, {OldName, Name}}}),
                    {reply, {ok, RenamedInterface}, State};
                Msg = {error, _} ->
                    ok = gen_event:notify(EventMgr, {update, {name, error, {OldName, Name}}}),
                    {reply, Msg, State}
            end
    end;
%% Updating status
%% {update, {status, Success, {Name, OldStatus, Status}}}
handle_call({update_status, Name, Status}, _From, #{table := Interfaces, event_mgr := EventMgr} = State) ->
    case ets:lookup(Interfaces, Name) of
        [] ->
            ok = gen_event:notify(EventMgr, {not_found, {status, Name}}),
            {reply, {error, doesnt_exist, Name}, State};
        [{Name, #interface{name = Name, ip = Ip, status = OldStatus}}] ->
            case make_interface(Name, Ip, Status) of
                {ok, UpdatedInterface} ->
                    true = ets:insert(Interfaces, {Name, UpdatedInterface}),
                    ok = gen_event:notify(EventMgr, {update, {status, ok, {Name, OldStatus, Status}}}),
                    {reply, {ok, UpdatedInterface}, State};
                Msg = {error, _} ->
                    ok = gen_event:notify(EventMgr, {update, {status, error, {Name, OldStatus, Status}}}),
                    {reply, Msg, State}
            end
        end;
%% Deleting an interface
%% {deleted, {Name}}
handle_call({delete, Name}, _From, #{table := Interfaces, event_mgr := EventMgr} = State) ->
    case ets:lookup(Interfaces, Name) of
        [] ->
            ok = gen_event:notify(EventMgr, {not_found, {delete, Name}}),
            {reply, {error, doesnt_exist, Name}, State};
        [{Name, _Interface}] ->
            true = ets:delete(Interfaces, Name),
            ok = gen_event:notify(EventMgr, {delete, {Name}}),
            {reply, {ok, Name}, State}
    end;
%% Interface retrieval
%% {get, Name}
handle_call({get, Name}, _From, #{table := Interfaces} = State) ->
    case ets:lookup(Interfaces, Name) of
        [] ->
            {reply, {error, doesnt_exist, Name}, State};
        [{Name, Interface}] ->
            {reply, {ok, Interface}, State}
    end;
%% Printing all existing interfaces
%% {list}
handle_call({list}, _From, #{table := Interfaces} = State) ->
    print_table(Interfaces),
    logger:info("[Print] Requested"),
    {reply, {ok}, State};
%% Fallback for unidentified calls
handle_call(Message, From, State) ->
    logger:info("[NIM Handle Call] Received ~p from ~p", [Message, From]),
    {reply, {ok}, State}.

%% Asynchronous helper functions
%% Finds an interface with a matching IP or returns false
find_ip(IP, [{_Name, Interface = #interface{ip = IP}} | _Tail]) ->
    Interface;
find_ip(IP, [_Head | Tail]) ->
    find_ip(IP, Tail);
find_ip(_IP, []) ->
    false.

%% Find IP
handle_cast({ping, Ip}, State = #{table := Interfaces, event_mgr := EventMgr}) ->
    %% Generate a list from the table
    try ets:tab2list(Interfaces) of
        InterfaceList ->
            %% Locate IP in the list of interfaces
            case find_ip(Ip, InterfaceList) of
                #interface{name = Name} ->
                    ok = gen_event:notify(EventMgr, {ping, {Ip, Name}});
                false ->
                    ok = gen_event:notify(EventMgr, {not_found, {ping, Ip}})
            end
    catch
        error:Reason ->
            io:format("Error occurred in accessing table to find IP: ~p~n", [Reason])
    end,
    {noreply, State};
%% Fallback cast
handle_cast(Message, State) ->
    logger:info("[NIM Handle Cast]: ~p received", [Message]),
    {noreply, State}. 

%% Close the process and notify the event manager
terminate(Reason, #{table := Interfaces} = _State) ->
    io:format("[Terminate: ~p] Reported to io~n", [Reason]),
    Result = table_handler:backup_tab(Interfaces),
    case Result of 
        ok ->
            logger:info("[Terminate: ~p] ETS table backed up successfully", [Reason]);
        error ->
            logger:error("[Terminate: ~p] ETS table backup failed", [Reason]);
        _ ->
            logger:error("[Terminate: ~p] Something else is happening you silly goose!", [Reason])
    end,
    ok.               

%% Unknown messages
handle_info(Msg, State) ->
    io:format("[Unexpected Message, NIM]: ~p", [Msg]),
    {noreply, State}.

%% Code change
code_change(_OldVsn, State, _Extra) ->
    {ok, State}.        





            
