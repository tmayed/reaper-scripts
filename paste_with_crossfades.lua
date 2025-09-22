-- Crossfade Paste - Step by Step Build
-- Starting simple and building up

----------------------------------------------------------------------------

local CROSSFADE_MS = 10
local HALF_FADE = CROSSFADE_MS / 2000  -- Convert to seconds (0.005 seconds)
local TIME_EPSILON = 0.000001 

----------------------------------------------------------------------------

local CMD_AUTO_FADE = 40040
local CMD_AUTO_CROSSFADE = 40041
local CMD_AUTO_FADE_SPLIT = 40069
local CMD_PASTE = 42398
local CMD_DELETE = 40006
 
----------------------------------------------------------------------------

local function getToggleStates(command_list)
    local states = {}
    for _, cmd in ipairs(command_list) do
        states[cmd] = reaper.GetToggleCommandState(cmd)
    end
    return states
end

----------------------------------------------------------------------------

local function disableToggles(states)
    for cmd, state in pairs(states) do
        if state == 1 then
            reaper.Main_OnCommand(cmd, 0)  -- Turn off
        end
    end
end

----------------------------------------------------------------------------

local function restoreToggles(states)
    for cmd, state in pairs(states) do
        if reaper.GetToggleCommandState(cmd) ~= state then
            reaper.Main_OnCommand(cmd, 0)  -- Toggle to match original
        end
    end
end

----------------------------------------------------------------------------

local function getSelectedTrack()
    local selected_tracks = {}
    for i = 0, reaper.CountTracks(0) - 1 do
        local track = reaper.GetTrack(0, i)
        if reaper.GetMediaTrackInfo_Value(track, "I_SELECTED") == 1 then
            table.insert(selected_tracks, track)
        end
    end
    
    if #selected_tracks == 0 then
        reaper.ShowMessageBox("Please select a track first", "No Track Selected", 0)
        return nil
    elseif #selected_tracks > 1 then
        reaper.ShowMessageBox("Please select only one track", "Multiple Tracks Selected", 0)
        return nil
    end
    
    return selected_tracks[1]
end

----------------------------------------------------------------------------

local function pasteAndValidateSingleItem()
    -- Paste audio reference and find number of items before and after
    local items_before = reaper.CountMediaItems(0)
    reaper.Main_OnCommand(CMD_PASTE, 0)  -- Paste
    local items_after = reaper.CountMediaItems(0)
    
    -- Check that only one item was pasted
    if items_after > items_before then
        if (items_after - items_before) > 1 then
            -- Multiple items pasted - this script can't handle that
            reaper.ShowMessageBox("This script only works with single audio clips. Please copy one piece of audio at a time.", "Multiple Items Error", 0)
            return false
        end
        -- Exactly one item pasted
        return true
    else
        -- Nothing was pasted
        reaper.ShowMessageBox("Nothing to paste - copy some audio first", "Empty Clipboard", 0)
        return false
    end
end

----------------------------------------------------------------------------

local function getTrackItemsAtPosition(track, position)
    local items_at_cursor = {}
    
    for i = 0, reaper.CountTrackMediaItems(track) - 1 do
        local item = reaper.GetTrackMediaItem(track, i)
        local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        
        -- Check if cursor is within this item's boundaries
        if position > item_start and position < item_end then
            table.insert(items_at_cursor, item)
        end
    end
    
    return items_at_cursor
end

----------------------------------------------------------------------------

local function splitItemsAtPosition(items, position)
    for _, item in ipairs(items) do
        reaper.SplitMediaItem(item, position)
    end
end

----------------------------------------------------------------------------

local function splitTrackAtPosition(track, position)

    local items_at_cursor = {}
    
    for i = 0, reaper.CountTrackMediaItems(track) - 1 do
        local item = reaper.GetTrackMediaItem(track, i)
        local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        
        -- Check if cursor is within this item's boundaries
        if position > item_start and position < item_end then
            table.insert(items_at_cursor, item)
        end
    end
    
    for _, item in ipairs(items_at_cursor) do
        reaper.SplitMediaItem(item, position)
    end

end

----------------------------------------------------------------------------

local function deleteItemsInRange(track, start_pos, end_pos)
    -- Process in reverse order for safe deletion
    for i = reaper.CountTrackMediaItems(track) - 1, 0, -1 do
        local item = reaper.GetTrackMediaItem(track, i)
        local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        
        -- Check if item is completely within the deletion range
        if item_start >= start_pos and item_end <= end_pos then
            reaper.DeleteTrackMediaItem(track, item)
        end
    end
end

----------------------------------------------------------------------------

local function createCrossfadeAtPosition(track, position, fade_length)
    local half_fade = fade_length / 2
    
    -- Find items that overlap with the crossfade region
    for i = 0, reaper.CountTrackMediaItems(track) - 1 do
        local item = reaper.GetTrackMediaItem(track, i)
        local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        
        -- Check if item overlaps the crossfade region
        if item_start < (position + half_fade) and item_end > (position - half_fade) then
            
            -- If item starts before crossfade center, it needs fade-out
            if item_start < position then
                reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", half_fade)
                reaper.SetMediaItemInfo_Value(item, "D_FADEOUTSHAPE", 0) -- Linear
            end
            
            -- If item starts after crossfade center start, it needs fade-in
            if item_start >= (position - half_fade) then
                reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN", half_fade)
                reaper.SetMediaItemInfo_Value(item, "D_FADEINSHAPE", 0) -- Linear
            end
        end
    end
end


----------------------------------------------------------------------------

local function clearFadesInRegion(track, start_pos, end_pos)
    for i = 0, reaper.CountTrackMediaItems(track) - 1 do
        local item = reaper.GetTrackMediaItem(track, i)
        local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        
        -- Check if item overlaps with the region
        if item_start < end_pos and item_end > start_pos then
            reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN", 0)
            reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", 0)
        end
    end
end

----------------------------------------------------------------------------

local function main()

    local auto_commands = {CMD_AUTO_FADE, CMD_AUTO_CROSSFADE, CMD_AUTO_FADE_SPLIT}
    local original_states = getToggleStates(auto_commands)
    disableToggles(original_states)

    --Validate track selection - ensure exactly one track is selected
    local target_track = getSelectedTrack()
    if not target_track then
        return  -- Error already shown by function
    end

    --Clear all selected items
    reaper.SelectAllMediaItems(0, false)

    --Store the cursor position so we can return to it later
    local start_paste = reaper.GetCursorPosition()
 
    --Reference Paste and validate single item
    if not pasteAndValidateSingleItem() then
        return  -- Error already shown by function
    end
  
    --Delete pasted audio reference
    reaper.Main_OnCommand(CMD_DELETE, 0)  -- Delete selected items

    --Store the cursor position of end of reference paste
    local end_paste = reaper.GetCursorPosition()
    
    --start of cut
    splitTrackAtPosition(target_track, start_paste + HALF_FADE)

    --end of cut
    splitTrackAtPosition(target_track, end_paste - HALF_FADE)

    --delete items between the cuts
    deleteItemsInRange(target_track, start_paste + HALF_FADE, end_paste - HALF_FADE)

    --position cursor at the original paste position for overlap
    reaper.SetEditCurPos(start_paste, false, false)

    --paste audio
    reaper.Main_OnCommand(CMD_PASTE, 0)

    --clear any existing fades in crossfade regions
    clearFadesInRegion(target_track, start_paste - HALF_FADE, start_paste + HALF_FADE)
    clearFadesInRegion(target_track, end_paste - HALF_FADE, end_paste + HALF_FADE)

    --create crossfade at the start boundary
    createCrossfadeAtPosition(target_track, start_paste, CROSSFADE_MS / 1000)

    --create crossfade at the end boundary  
    createCrossfadeAtPosition(target_track, end_paste, CROSSFADE_MS / 1000)

    --Clear all selected items
    reaper.SelectAllMediaItems(0, false)

    --put cursor back to start of the paste
    reaper.SetEditCurPos(start_paste, false, false)

    restoreToggles(original_states)

end

----------------------------------------------------------------------------

-- Execute
main()