%% rpc_receiver.erl / JSON-RPC to Interface Server Boundary Module
%% Ben Henshaw, 2026, Data Ductus, Inc.
%%
%% Utility for taking JSON-RPC files and dispatching directive messages to a 
%% network interface gen_server for interface CRUD operations.
-module(rpc_receiver).
-export([handle_request/2]).

%% handle_request/2
%% JsonFile -> JSON-RPC filepath
%% Processor -> Interface server process ID
handle_request(JsonFile, Processor) ->
    %% Read the file into a binary
    case file:read_file(JsonFile) of
        {ok, JsonBin} ->
            %% Verify that the file represents valid JSONRPC
            case validate_request(JsonBin) of
                {ok, Method, Params, Id} ->
                    %% Dispatch the method and parameters to the processor PID
                    dispatch(Method, Params, Id, Processor);
                {error, Id, Code, Message} ->
                    error_response(Id, Code, Message)
            end;
        {error, Reason} ->
            error_response(null, -32001, reason_to_message(Reason))
    end.

%% Helper functions
%% Decodes JSON-RPC binaries and prompts validation, or returns an error message
validate_request(JsonBin) ->
    %% Decode the binary (returns a raw map as of OTP 27)
    try json:decode(JsonBin) of
        %% If a map is present, pass to validate_map
        JsonMap when is_map(JsonMap) ->
            validate_map(JsonMap);
        %% If any other result returns, throw an error
        _ ->
            {error, null, -32700, <<"Invalid JSON payload">>}
    %% Catch any errors that may occur from json:decode
    catch
        error:Reason ->
            {error, null, -32700, reason_to_message(Reason)}
    end.

%% Validates a map by checking for JSON-RPC-specific fields
validate_map(#{<<"jsonrpc">> := <<"2.0">>, <<"method">> := Method, <<"id">> := Id} = JsonMap) ->
    %% Filter by method
    case Method of
        %% Generate a new interface
        <<"generate">> ->
            with_params(JsonMap, Id, fun validate_generate/2);
        %% Update an interface's IP
        <<"update_ip">> ->
            with_params(JsonMap, Id, fun validate_update_ip/2);
        %% Update a name
        <<"update_name">> ->
            with_params(JsonMap, Id, fun validate_update_name/2);
        %% Update a status
        <<"update_status">> ->
            with_params(JsonMap, Id, fun validate_update_status/2);
        %% Deleete an interface
        <<"delete">> ->
            with_params(JsonMap, Id, fun validate_delete/2);
        %% List extant interfaces
        <<"list">> ->
            {ok, list, #{}, Id};
        %% Ping an interface by IP
        <<"ping">> ->
            with_params(JsonMap, Id, fun validate_ping/2);
        %% Get an interface
        <<"get">> ->
            with_params(JsonMap, Id, fun validate_get/2);
        %% Catch unknown methods
        UnknownMethod ->
            {error, Id, -32601, <<<<"Unknown method: ">>/binary, UnknownMethod/binary>>}
    end;
%% Catch JSON-RPC mismatch
validate_map(#{<<"id">> := Id}) ->
    {error, Id, -32600, <<"Invalid JSON-RPC request">>};
validate_map(_) ->
    {error, null, -32600, <<"Invalid JSON-RPC request">>}.

%% Functional parameter validation
with_params(#{<<"params">> := Params}, Id, Validator) when is_map(Params) ->
    Validator(Params, Id);
with_params(_, Id, _Validator) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Validation functions that enforce the presence of specific parameter mappings
%% Interface generation
validate_generate(#{<<"ip">> := _Ip, <<"name">> := _Name, <<"status">> := Status} = Params, Id) ->
    %% An interface status can be `up`, `down`, or `unknown`
    case Status of
        <<"up">> ->
            {ok, generate_interface_up, Params, Id};
        <<"down">> ->
            {ok, generate_interface_down, Params, Id};
        <<"unknown">> ->
            {ok, generate_interface, Params, Id};
        _ ->
            {error, Id, -32602, <<"Invalid status">>}
    end;
validate_generate(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% IP update
validate_update_ip(#{<<"ip">> := _Ip, <<"name">> := _Name} = Params, Id) ->
    {ok, update_ip, Params, Id};
validate_update_ip(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Name update
validate_update_name(#{<<"old_name">> := _OldName, <<"name">> := _Name} = Params, Id) ->
    {ok, update_name, Params, Id};
validate_update_name(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Status update
validate_update_status(#{<<"name">> := _Name, <<"status">> := Status} = Params, Id) ->
    case status_binary_to_atom(Status) of
        {ok, _StatusAtom} ->
            {ok, update_status, Params, Id};
        error ->
            {error, Id, -32602, <<"Invalid status">>}
    end;
validate_update_status(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Interface deletion
validate_delete(#{<<"name">> := _Name} = Params, Id) ->
    {ok, delete, Params, Id};
validate_delete(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Interface retrieval
validate_get(#{<<"name">> := _Name} = Params, Id) ->
    {ok, get, Params, Id};
validate_get(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% IP ping
validate_ping(#{<<"ip">> := _Ip} = Params, Id) ->
    {ok, ping, Params, Id};
validate_ping(_, Id) ->
    {error, Id, -32602, <<"Invalid params">>}.

%% Maps a method to an invocation message
dispatch(Method, Params, Id, Processor) ->
    case map_method(Method, Params) of
        %% For asynchronous commands (generate, update, list)
        {ok, {call, Message}} ->
            reply_from_processor(Id, gen_server:call(Processor, Message));
        %% For synchronous commands (ping)
        {ok, {cast, Fun, Arg}} ->
            %% Dyanamically call the cast function from network_interface_manager instead of defining it locally
            %% network_interface_manager contains internal validation logic for parsing valid IPs
            ok = apply(network_interface_manager, Fun, [Processor, Arg]),
            accepted_response(Id);
        {error, Code, Message} ->
            error_response(Id, Code, Message)
    end.

%% Responsible for converting binary strings native to JSON-RPC into strings that are
%%  legible to the gen_server
map_method(generate_interface_up, Params) ->
    #{<<"ip">> := BinIp, <<"name">> := BinName} = Params,
    {ok, {call, {generate, binary_to_list(BinName), binary_to_list(BinIp), up}}};
map_method(generate_interface_down, Params) ->
    #{<<"ip">> := BinIp, <<"name">> := BinName} = Params,
    {ok, {call, {generate, binary_to_list(BinName), binary_to_list(BinIp), down}}};
map_method(generate_interface, Params) ->
    #{<<"ip">> := BinIp, <<"name">> := BinName} = Params,
    {ok, {call, {generate, binary_to_list(BinName), binary_to_list(BinIp), unknown}}};
map_method(update_ip, Params) ->
    #{<<"ip">> := BinIp, <<"name">> := BinName} = Params,
    {ok, {call, {update_ip, binary_to_list(BinName), binary_to_list(BinIp)}}};
map_method(update_name, Params) ->
    #{<<"old_name">> := BinOldName, <<"name">> := BinName} = Params,
    {ok, {call, {update_name, binary_to_list(BinOldName), binary_to_list(BinName)}}};
map_method(update_status, Params) ->
    #{<<"status">> := BinStatus, <<"name">> := BinName} = Params,
    case status_binary_to_atom(BinStatus) of
        {ok, Status} ->
            {ok, {call, {update_status, binary_to_list(BinName), Status}}};
        error ->
            {error, -32602, <<"Invalid status">>}
    end;
map_method(delete, Params) ->
    #{<<"name">> := BinName} = Params,
    {ok, {call, {delete, binary_to_list(BinName)}}};
map_method(get, Params) ->
    #{<<"name">> := BinName} = Params,
    {ok, {call, {get, binary_to_list(BinName)}}};
map_method(list, _Params) ->
    {ok, {call, {list}}};
map_method(ping, Params) ->
    #{<<"ip">> := BinIp} = Params,
    {ok, {cast, ping_ip, binary_to_list(BinIp)}}.

%% Takes response from processor call and generates a JSON-RPC response
reply_from_processor(Id, {ok, Result}) ->
    success_response(Id, Result);
reply_from_processor(Id, {error, Reason}) ->
    error_response(Id, -32000, reason_to_message(Reason));
reply_from_processor(Id, Result) ->
    success_response(Id, Result).

%% Structured functions for generating valid JSON-RPC
success_response(Id, Result) ->
    #{
        <<"jsonrpc">> => <<"2.0">>,
        <<"result">> => Result,
        <<"id">> => Id
    }.

accepted_response(Id) ->
    #{
        <<"jsonrpc">> => <<"2.0">>,
        <<"result">> => <<"accepted">>,
        <<"id">> => Id
    }.

error_response(Id, Code, Message) ->
    #{
        <<"jsonrpc">> => <<"2.0">>,
        <<"error">> => #{
            <<"code">> => Code,
            <<"message">> => Message
        },
        <<"id">> => Id
    }.

%% Converts any provided reason into JSON-RPC compatible binary strings
reason_to_message(Reason) when is_binary(Reason) ->
    Reason;
reason_to_message(Reason) when is_atom(Reason) ->
    atom_to_binary(Reason, utf8);
reason_to_message(Reason) ->
    %% Build formatted text as data before converting to binary
    list_to_binary(io_lib:format("~p", [Reason])).

%% Helper functions for generating status atoms
status_binary_to_atom(<<"up">>) ->
    {ok, up};
status_binary_to_atom(<<"down">>) ->
    {ok, down};
status_binary_to_atom(<<"unknown">>) ->
    {ok, unknown};
status_binary_to_atom(_) ->
    error.
