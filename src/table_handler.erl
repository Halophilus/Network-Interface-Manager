%% table_handler.erl / Table Handler Utility Module
%% Ben Henshaw, 2026, Data Ductus Inc.
%%
%% Handles operations related to backing up and loading interface data
%% Utilizes ETS table behavior to enable local disk backups, includes error handling
%% handling for common file ownership issues.
-module(table_handler). 
-export([load_tab/0, backup_tab/1]). 

%% Helper function for pulling the backup table filepath/name
%% Verifies that the file exists, or returns an error
get_backup_filepath() ->
    %% Bind static filename
    Filename = "backup_table.ets",
    %% Grab the priv directory for the app
    PrivDir = case code:priv_dir(network_manager_application) of
        {error, bad_name} -> "priv";
        Dir -> Dir
    end,
    %% Generate the filepath
    Filepath = filename:join([PrivDir, Filename]),
    %% Verify that the file exists
    case file:read_file_info(Filepath) of
        {ok, _FileInfo} -> {ok, Filepath};
        {error, Reason} -> 
            case Reason of
                %% If the file doesn't exist, this is manageable at runtime
                enoent -> {error, Filepath};
                %% If some other permission/access error occurs, there is a deeper problem
                _ -> throw({broken_filepath, Filepath})
            end  
    end. 

%% Wrapper function that talks through the console depending on file existence or file system errors
handle_filepath() ->
    try get_backup_filepath() of
        %% The file exists
        {ok, Filepath} -> {ok, {filepath, Filepath}};
        %% The file doesn't exist
        {error, Filepath} -> {no_file, {filepath, Filepath}}
    catch
        error:Reason ->
            io:format("Error in accessing priv directory: ~p, backups may be unstable.~n", [Reason]),
            {error, Reason}
    end.

%% Helper function for creating a new table
%% Aborts process on failure
create_interface_table() ->
    ets:new(interfaces, [set]).

%% Creates a disk backup of the ETS table upon termination
create_backup(Interfaces) ->
    %% Attempt filepath access
    Result = case handle_filepath() of
        %% 
        {ok, {filepath, Filepath}} -> 
            ets:tab2file(Interfaces, Filepath);
        {no_file, {filepath, Filepath}} -> 
            ets:tab2file(Interfaces, Filepath);
        Reason -> 
            Reason
    end,
    %% Alter return depending on outcome of table backup
    case Result of 
         ok ->
            io:format("Interfaces table successfully backed up~n"), ok;
        _ ->
            io:format("Interfaces table backup failed: ~p~n", [Result]), error
    end.

%% Loads ETS table from file
%% Generates a new table if the file doesn't exist
load_tab() ->
    %% Attempt filepath access
    Tab = case handle_filepath() of
        %% Success
        {ok, {filepath, Filepath}} ->
            %% Try to load the backup table
            case ets:file2tab(Filepath) of
                %% Success, pattern-match Tab
                {ok, TabFromFile} -> 
                    io:format("File successfully converted to table~n"),
                    TabFromFile;
                %% Failure, new table created in memory
                Reason -> 
                    io:format("Table file corrupted: ~p~n", [Reason]),
                    create_interface_table()     
            end;
        %% Failure
        {Case, _} -> 
            %% Print an appropriate message, create a new table
            case Case of
                no_file -> io:format("Backup table file not present. Generating a new table in memory...~n");
                error -> io:format("Error accessing filepath. Generating a new table in memory...~n")
            end,
            create_interface_table()
    end,
    Count = ets:info(Tab, size),
    {Tab, Count}. 

%% Backs up ETS to file if one exists in memory
backup_tab(Interfaces) ->
    case create_backup(Interfaces) of
        ok -> io:format("Backup created successfully.~n"), ok;
        error -> io:format("Backup failed.~n"), error
    end.    
