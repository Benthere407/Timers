--[[
* timers - Copyright (c) 2022 The Mystic
*
* This file is part of Timers for Ashita.
*
* Timers is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* Timers is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with Timers.  If not, see <https://www.gnu.org/licenses/>.
--]]

require('timer')
require('timer_common')

local prims     = require('primitives');
local scaling   = require('scaling')
local yuna      = require('theme_yuna')
local themes    = require('themes')

local default_settings = T{
    enabled = true,
    hide_in_menus = false,  -- hide while a game menu is open (for plain Ashita: under VanaCore the menus go over the panels)
    -- 'default': Ashita fonts and primitives (everything below)
    -- 'yunaui':  drawn with ImGui in YunaUI's look (theme_yuna.lua, settings in yuna)
    theme = 'default',
    yuna = yuna.DEFAULTS,   -- (deep-copied with the rest in TimerGroup:new)
    enable_background = false,
    font_height = 8,
    font_bg_color = 0x00000000,
    font_bg_visible = false,
    font_family = 'Arial',
    name_font_color = 0xFFFFFFFF,
    name_outline_color = 0xFF000000,
    time_font_color = 0xFFFFFFFF,
    time_outline_color = 0xFF000000,
    bar_border_visible = true,
    bar_border_color = 0x80000000,
    bar_height = 3,
    bar_length = 100,       -- % of the row's width
    bar_offset_x = 0,
    bar_offset_y = 0,
    row_gap = 0,            -- px added between rows (can be negative)
    bar_width = 194,
    stretch = 0,            -- px added to the row and its bar alone (the gaps round the bar stay)
    max_height = 543,
    grow_up = false,
    sort_mode = 0,
    sort_reverse = false,
    enable_icons = true,
    icon_scale = 0.5,
    icon_offset_x = 0,
    icon_offset_y = 0,
    name_font_offset_x = 2,
    name_font_offset_y = 0,
    timer_font_offset_x = -2,
    timer_font_offset_y = 0,
    name_align = 'left',    -- where the name sits in its row: 'left', 'center' or 'right'
    time_align = 'right',   -- the countdown, the same
    padding = T{ 0,0,0,0 },

    -- Background Primitive Settings
    background = T{
        border_visible = false,
        border_color = 0xFF000000,
        border_flags = FontBorderFlags.All,
        border_sizes = '1,1,1,1',
        visible = false,
        color = 0x40000000,
        can_focus = false,
        locked = true,
        width = 200,
        height = 0,
        position_x = 800,
        position_y = 500
    },

    thresholds = {
        t75 = 30,
        t50 = 20,
        t25 = 10,
    },

    colors = {
        color100 = 0xFF00FF00,
        color75  = 0xFFFFFF33,
        color50  = 0xFFFFA64D,
        color25  = 0xFFFF0000,
    },

    -- FFXI menu style background: alternating light/dark horizontal lines that
    -- fade from the top colors to the bottom colors.  Drawn on top of the plain
    -- background (set the plain background's alpha to 0 if you only want the lines).
    menu_bg = T{
        enabled = false,
        thickness = 2,        -- height of each line in pixels
        opacity = 100,        -- 0-100, multiplies the alpha of all four colors
        light_top    = 0xFF1B1A41,
        light_bottom = 0xFF252459,
        dark_top     = 0xFF120D35,
        dark_bottom  = 0xFF191249,
    },

    -- Include/exclude filter.  Names are matched case-insensitively.
    --   only_checked = false: everything is shown except names in 'hide'
    --   only_checked = true:  only names in 'show' are shown
    filter = T{
        only_checked = false,
        show = T{},
        hide = T{},
    },
}

-- Number of line primitives each panel owns.  Two lines (light + dark) make one band, so
-- a panel can show MENU_LINE_POOL / 2 bands before the line thickness is increased
-- automatically to keep the whole panel covered.
local MENU_LINE_POOL = 128

local function lerp_color(c1, c2, t, opacity)
    local function ch(shift)
        local a = bit.band(bit.rshift(c1, shift), 0xFF)
        local b = bit.band(bit.rshift(c2, shift), 0xFF)
        return a + ((b - a) * t)
    end
    local function r(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end

    local a = r(ch(24) * opacity)
    local v = bit.bor(bit.lshift(a, 24), bit.lshift(r(ch(16)), 16))
    v = bit.bor(v, bit.bor(bit.lshift(r(ch(8)), 8), r(ch(0))))
    if v < 0 then v = v + 4294967296 end
    return v
end

TimerGroup = T{
    bg = nil,
    timers = {},
    active_timers = 0,

    settings = {}
}

function table.table_copy(t)
    local t2 = {}

    for k, v in pairs(t) do
        if type(v) == 'table' then
            t2[k] = table.table_copy(v)
        else
            t2[k] = v
        end
    end

    return t2
end

function TimerGroup:default_settings()
    return default_settings
end

function TimerGroup:new(o)
    local o = o or {}
    setmetatable(o, self)
    self.__index = self

    o.settings = table.table_copy(default_settings)
    o.bg = prims.new(o.settings.background);

    -- Names seen in this panel during this session (lowercase -> display name).
    -- Used to populate the filter tab.  Not saved.
    o.seen = {}

    -- Menu style background lines.  Created right after the background and before
    -- the timers so they are drawn underneath the bars and text.
    o.stripes = {}
    for i = 1, MENU_LINE_POOL do
        o.stripes[i] = prims.new({
            visible = false,
            color = 0xFF000000,
            can_focus = false,
            locked = true,
            border_visible = false,
            border_color = 0x00000000,
            border_flags = FontBorderFlags.All,
            border_sizes = '0,0,0,0',
            width = 1,
            height = 1,
            position_x = 0,
            position_y = 0,
        })
    end

    -- Players can have no more than 32 statuses at once.
    -- Create 32 potential timer slots
    o.timers = {}
    for i = 0, 31 do
        local t = Timer:new(nil, nil, nil, 0, 0)
        t:hide()
        t.active = false
        t.thresholds = o.settings.thresholds
        t.colors = o.settings.colors

        o.timers[i + 1] = t
    end

    o.bg.width = o.settings.bar_width + o.settings.padding[1] + o.settings.padding[3]
    
    o:hide()
    return o
end

function TimerGroup:destroy()
    for k, v in pairs(self.timers) do
        if v then 
            v:destroy()
            self.timers[k] = nil
        end
    end

    for _, p in ipairs(self.stripes or {}) do p:destroy() end
    self.stripes = {}

    self.bg:destroy()
end

function TimerGroup:clear()
    for k, v in pairs(self.timers) do
        if not v.active then break end
        if v then
            v.active = false
            v:hide()
        end
    end
end

function TimerGroup:clear_by_key(key)
    for k, v in pairs(self.timers) do
        if not v.active then break end
        if v and v.key == key then 
            v.active = false
            v:hide()
        end
    end
end

function TimerGroup:get_by_name(name)
    for _, v in pairs(self.timers) do
        if not v.active then break end
        if v and name:lower() == v.name:lower() then return v end
    end

    return nil
end

function TimerGroup:get_by_name_and_key(name, key)
    for _, v in pairs(self.timers) do
        if not v.active then break end
        if v and name:lower() == v.name:lower() and v.key == key then 
            return v
        end
    end

    return nil
end

function TimerGroup:get_by_key(key)
    for _, v in pairs(self.timers) do
        if not v.active then break end
        if v and v.key == key then return v end
    end

    return nil
end

function TimerGroup:hide()
    self:hide_menu_bg()

    for _, v in pairs(self.timers) do
        if not v.active then break end
        if v then v:hide() end
    end

    self.bg.visible = false
    self.shown = false
end

function TimerGroup:show()
    -- Never show if the panel is set as hidden
    if not self.settings.enabled then
        -- And make sure that it's already hidden
        self:hide()
        return
    end

    self:move_to(self.settings.background.position_x, self.settings.background.position_y)
    self.bg.visible = self.settings.enable_background
    self.shown = true               -- (on screen: a right-click on it opens the settings)

    for _, v in pairs(self.timers) do
        if not v.active then break end
        if v then v:show() end
    end

end

-- x,y is the panel's anchor.  When growing down the anchor is the top-left corner,
-- when growing up it is the bottom-left corner.  Individual timer positions are
-- calculated every frame in render().
function TimerGroup:move_to(x, y)
    -- Do this so the position gets saved in the settings
    self.settings.background.position_x = x
    self.settings.background.position_y = y

    self.bg.position_x = x
    if self.settings.grow_up then
        self.bg.position_y = y - (self.bg.height or 0)
    else
        self.bg.position_y = y
    end
end

-- Switch growth direction without making the panel jump on screen.
function TimerGroup:set_grow_up(flag)
    flag = flag and true or false
    if (self.settings.grow_up and true or false) == flag then return end

    local top = self.bg.position_y
    local height = self.bg.height or 0

    self.settings.grow_up = flag
    self.settings.background.position_y = flag and (top + height) or top
end

function TimerGroup:update_timer_settings()
    for i = 1, 32 do
        local t = self.timers[i]

        t.bg.height = self.settings.bar_height
        t.width = self.settings.bar_width
        t.stretch = self.settings.stretch or 0

        t.name_font.font_family = self.settings.font_family
        t.name_font.font_height = scaling.scale_f(self.settings.font_height)
        t.name_font.background.color = self.settings.font_bg_color
        t.name_font.background.visible = self.settings.font_bg_visible

        t.time_font.font_family = self.settings.font_family
        t.time_font.font_height = scaling.scale_f(self.settings.font_height)
        t.time_font.background.color = self.settings.font_bg_color
        t.time_font.background.visible = self.settings.font_bg_visible

        t.name_color = self.settings.name_font_color
        t.name_outline_color = self.settings.name_outline_color
        t.time_color = self.settings.time_font_color
        t.time_outline_color = self.settings.time_outline_color
        t.border_visible = self.settings.bar_border_visible
        t.border_color = self.settings.bar_border_color

        t.thresholds = self.settings.thresholds
        t.colors = self.settings.colors
        t.padding = self.settings.padding

        t.enable_icons = self.settings.enable_icons
        t.icon_scale = self.settings.icon_scale
        t.icon_offset_x = self.settings.icon_offset_x
        t.icon_offset_y = self.settings.icon_offset_y
        t.name_font_offset_x = self.settings.name_font_offset_x
        t.name_font_offset_y = self.settings.name_font_offset_y
        t.timer_font_offset_x = self.settings.timer_font_offset_x
        t.timer_font_offset_y = self.settings.timer_font_offset_y
        t.bar_length = self.settings.bar_length or 100
        t.bar_offset_x = self.settings.bar_offset_x or 0
        t.bar_offset_y = self.settings.bar_offset_y or 0
        t.name_align = self.settings.name_align or 'left'
        t.time_align = self.settings.time_align or 'right'
    end
end

function TimerGroup:apply_settings()
    self.bg.border_visible = self.settings.background.border_visible
    self.bg.border_color = self.settings.background.border_color
    self.bg.border_sizes = self.settings.background.border_sizes
    self.bg.visible = self.settings.background.visible
    self.bg.color = self.settings.background.color

    self:update_timer_settings()
    self:move_to(self.settings.background.position_x, self.settings.background.position_y)
end

-- A Default-based theme's look goes onto the panel's own settings, which the fonts and bars read
-- (only when it changed: setting a font rebuilds it)
function TimerGroup:apply_default_look(look)
    local parts = {}
    for _, k in ipairs(themes.DEFAULT_KEYS) do
        local v = look[k]
        if type(v) == 'table' then
            for _, k2 in ipairs({ 't75', 't50', 't25', 'color100', 'color75', 'color50', 'color25' }) do
                if v[k2] ~= nil then parts[#parts + 1] = tostring(v[k2]) end
            end
        else
            parts[#parts + 1] = tostring(v)
        end
    end
    local sig = table.concat(parts, '|')
    if sig == self._look_sig then return end
    self._look_sig = sig
    for _, k in ipairs(themes.DEFAULT_KEYS) do
        local v = look[k]
        self.settings[k] = (type(v) == 'table') and table.table_copy(v) or v
    end
    self:update_timer_settings()
end

function TimerGroup:update_settings()
    -- Do this so these get saved in the settings
    self.settings.background.border_visible = self.bg.border_visible
    self.settings.background.border_color = self.bg.border_color
    self.settings.background.visible = self.bg.border_visible
    self.settings.background.color = self.bg.color

    self:update_timer_settings()
end

-- Copy this panel's look to another --------------------------------------------

-- Settings that belong to a panel, not to its look: where it is, which way it grows,
-- its order, whether it shows and its filters.  (background: only its look is copied, below.)
local NOT_COPIED = { enabled = true, grow_up = true, sort_mode = true, sort_reverse = true,
                     filter = true, background = true, hide_in_menus = true }

local function copy_value(v) return (type(v) == 'table') and table.table_copy(v) or v end

-- The panel's look as a plain table (for copying it, or saving it to a file): every theme's
-- settings, the layout, and the background's colour and border (kept on the primitive)
function TimerGroup:export_look()
    local t = {}
    for k, v in pairs(self.settings) do
        if not NOT_COPIED[k] then t[k] = copy_value(v) end
    end
    -- (a primitive's border_sizes reads back as a table but is set from a '1,1,1,1' string,
    -- so it is taken from the settings)
    t.bg = { color = self.bg.color, border_visible = self.bg.border_visible, border_color = self.bg.border_color,
             border_sizes = self.settings.background.border_sizes }
    return t
end

-- Puts a look from export_look on this panel (its place, order, filters and visibility stay)
function TimerGroup:import_look(t)
    if type(t) ~= 'table' then return end
    for k, v in pairs(t) do
        if k ~= 'bg' and not NOT_COPIED[k] then self.settings[k] = copy_value(v) end
    end
    local bg = t.bg
    if type(bg) == 'table' then
        if bg.color ~= nil then self.bg.color = bg.color end
        if bg.border_visible ~= nil then self.bg.border_visible = bg.border_visible end
        if bg.border_color ~= nil then self.bg.border_color = bg.border_color end
        if type(bg.border_sizes) == 'string' then
            self.settings.background.border_sizes = bg.border_sizes
            self.bg.border_sizes = bg.border_sizes
        end
    end
    self._stripe_sig = nil   -- (redraw the menu style lines)
    self:update_settings()
end

function TimerGroup:copy_look_to(other)
    if other == nil or other == self then return end
    other:import_look(self:export_look())
end

-- Menu style background -----------------------------------------------------

function TimerGroup:get_menu_bg()
    local m = self.settings.menu_bg
    if type(m) ~= 'table' then
        m = table.table_copy(default_settings.menu_bg)
        self.settings.menu_bg = m
    end
    for k, v in pairs(default_settings.menu_bg) do
        if m[k] == nil then m[k] = v end
    end
    return m
end

function TimerGroup:reset_menu_bg_colors()
    local m = self:get_menu_bg()
    local d = default_settings.menu_bg
    m.light_top, m.light_bottom, m.dark_top, m.dark_bottom = d.light_top, d.light_bottom, d.dark_top, d.dark_bottom
    m.thickness, m.opacity = d.thickness, d.opacity
end

function TimerGroup:hide_menu_bg()
    self._stripe_sig = nil
    -- Performance: this runs every frame while the menu style is off or a YunaUI theme draws
    -- the panel, and turning off all 128 strips one by one each time cost hundreds of calls a
    -- frame.  They stay off until update_menu_bg lays them again, so skip it when they are.
    if self._stripes_hidden then return end
    for _, p in ipairs(self.stripes or {}) do p.visible = false end
    self._stripes_hidden = true
end

-- Lays the light/dark lines over the panel background.  Only does work when the panel's
-- size/position or the settings change.
function TimerGroup:update_menu_bg()
    local m = self:get_menu_bg()
    if not m.enabled or not self.settings.enable_background then
        self:hide_menu_bg()
        return
    end

    local x = math.floor(self.bg.position_x + 0.5)
    local y = math.floor(self.bg.position_y + 0.5)
    local w = math.ceil(self.bg.width)
    local h = math.ceil(self.bg.height)

    local sig = table.concat({ x, y, w, h, m.thickness, m.opacity,
                               m.light_top, m.light_bottom, m.dark_top, m.dark_bottom }, '|')
    if sig == self._stripe_sig then return end
    self._stripe_sig = sig
    self._stripes_hidden = false     -- (some may be shown below: hide_menu_bg must hide them again)

    if h <= 0 or w <= 0 then
        for _, p in ipairs(self.stripes) do p.visible = false end
        return
    end

    local pool = #self.stripes
    local thick = math.max(1, math.floor(m.thickness or 2))
    local max_bands = math.floor(pool / 2)
    if math.ceil(h / (thick * 2)) > max_bands then
        thick = math.ceil(h / (max_bands * 2))
    end
    local opacity = math.max(0, math.min(100, m.opacity or 100)) / 100

    local n = 0
    local offset = 0
    while offset < h and n < pool do
        for k = 0, 1 do
            local top = offset + (k * thick)
            local seg = math.min(thick, h - top)
            if seg <= 0 or n >= pool then break end

            n = n + 1
            local p = self.stripes[n]
            local t = (top + (seg / 2)) / h
            local from = (k == 0) and m.light_top or m.dark_top
            local to   = (k == 0) and m.light_bottom or m.dark_bottom

            p.position_x = x
            p.position_y = y + top
            p.width = w
            p.height = seg
            p.color = lerp_color(from, to, t, opacity)
            p.visible = true
        end
        offset = offset + (thick * 2)
    end

    for i = n + 1, pool do self.stripes[i].visible = false end
end

-- Filter helpers ------------------------------------------------------------

function TimerGroup:get_filter()
    local f = self.settings.filter
    if type(f) ~= 'table' then
        f = { only_checked = false, show = {}, hide = {} }
        self.settings.filter = f
    end
    if type(f.show) ~= 'table' then f.show = {} end
    if type(f.hide) ~= 'table' then f.hide = {} end
    return f
end

-- lowercase name -> true/false for every explicitly configured name
function TimerGroup:filter_map()
    local f = self:get_filter()
    if self._fmap == nil or self._fmap_src ~= f or self._fmap_dirty then
        local m = {}
        for _, n in ipairs(f.hide) do m[tostring(n):lower()] = false end
        for _, n in ipairs(f.show) do m[tostring(n):lower()] = true end
        self._fmap = m
        self._fmap_src = f
        self._fmap_dirty = false
    end
    return self._fmap, f
end

function TimerGroup:is_name_visible(name)
    return self:is_lname_visible(name:lower())
end

-- is_name_visible for a name already in lowercase
function TimerGroup:is_lname_visible(lname)
    local m, f = self:filter_map()
    local v = m[lname]
    if v == nil then return not f.only_checked end
    return v
end

function TimerGroup:set_name_visible(name, visible)
    local _, f = self:filter_map()
    local key = name:lower()

    for _, list in ipairs({ f.show, f.hide }) do
        for i = #list, 1, -1 do
            if tostring(list[i]):lower() == key then table.remove(list, i) end
        end
    end

    table.insert(visible and f.show or f.hide, name)
    self._fmap_dirty = true
    self.filter_version = (self.filter_version or 0) + 1
end

-- Replaces the whole filter (used when loading a saved filter set).
function TimerGroup:set_filter(only_checked, show, hide)
    local f = self:get_filter()
    f.only_checked = only_checked and true or false
    f.show = {}
    f.hide = {}
    for _, n in ipairs(show or {}) do table.insert(f.show, tostring(n)) end
    for _, n in ipairs(hide or {}) do table.insert(f.hide, tostring(n)) end
    self._fmap_dirty = true
    self.filter_version = (self.filter_version or 0) + 1
end

-- items: array of { name, duration (frames), target, icon_id, mode, start_time, overdue, blink_last }
-- title: shown over the panel while the samples run
function TimerGroup:start_preview(items)
    self.preview = { t0 = os.clock(), items = items }   -- (.title, .outline: the Test settings, set by conf_ui)
end

function TimerGroup:stop_preview()
    self.preview = nil
end

-- Clears every explicit entry.  only_checked=false shows everything,
-- only_checked=true hides everything until items are checked again.
function TimerGroup:reset_filter(only_checked)
    local f = self:get_filter()
    f.only_checked = only_checked and true or false
    f.show = {}
    f.hide = {}
    self._fmap_dirty = true
    self.filter_version = (self.filter_version or 0) + 1
end

--[[
    Param is a table of bars with the structure:
    {name=<name>, duration=<duration>, remains=<remains>, mode=<mode>, key=<key>, icon_id=<id>,
     filter_name=<name used by the include/exclude filter; defaults to name>,
     start_time=<ms timestamp the timer was cast, for Cast Order>, target=<target name, for Target sort>,
     blink=<true to blink the timer while it is still running>}
    opts (optional) overrides the saved sort: { sort_mode=<SortMode>, sort_reverse=<bool> }
]]
-- A bar's filter name (FilterBaseName) and its lowercase, remembered per name: the names are a
-- small set (spells, abilities, buffs, with targets), so the cache is just emptied if it grows big.
local base_cache, base_count = {}, 0
function BaseNameOf(name)
    name = name or ''
    local e = base_cache[name]
    if e == nil then
        if base_count >= 4096 then base_cache, base_count = {}, 0 end
        local f = FilterBaseName(name)
        e = { f, f:lower() }
        base_cache[name] = e
        base_count = base_count + 1
    end
    return e[1], e[2]
end

function TimerGroup:render(bars, opts)
    self:clear()

    -- A game menu is open: the panel can't go under it, so it steps out of the way
    if gGameMenuOpen and self.settings.hide_in_menus == true then
        self:hide()
        return
    end

    -- Apply the include/exclude filter and drop timers that have been overdue too long.
    -- live: the names running right now, shown or not (the Filters page's Active view)
    local list = {}
    local live = {}
    self.live = live
    for _, b in ipairs(bars) do
        -- (Performance: FilterBaseName and lower() made new strings for every bar every frame;
        -- both are remembered per name now, see BaseNameOf)
        local fname, lname = BaseNameOf(b.filter_name or b.name)
        if fname ~= '' then
            self.seen[lname] = fname
            live[lname] = fname
        end

        local remains = b.remains or 0
        if remains > -OVERDUE_LIMIT and (fname == '' or self:is_lname_visible(lname)) then
            table.insert(list, b)
        end
    end

    -- Sample timers for the config window's Test button.  They loop so the panel stays populated.
    if self.preview then
        local elapsed = (os.clock() - self.preview.t0) * 60
        for _, p in ipairs(self.preview.items) do
            local period = p.duration + (p.overdue and OVERDUE_LIMIT or 0)
            local remains = p.duration - (elapsed % period)
            table.insert(list, {
                name = p.name, duration = p.duration, remains = remains, mode = p.mode,
                icon_id = p.icon_id, start_time = p.start_time, target = p.target, kind = p.kind,
                blink = (p.blink_last == true) and remains > 0 and remains <= (5 * 60),
            })
        end
    end

    if not self.settings.enabled or #list <= 0 then
        self:hide()
        return
    else
        self:show()
    end

    local pad = self.settings.padding
    local look, base = themes.look(self)
    local themed = yuna.is_theme(base)
    if not themed then self:apply_default_look(look) end
    local row_h = themed and yuna.row_height(look) or math.max(1, self.timers[1]:get_height() + pad[4] + (look.row_gap or 0))

    -- How many rows fit in the configured maximum height
    local count = 0
    for i = 1, math.min(#list, 32) do
        if pad[2] + (row_h * i) > self.settings.max_height then break end
        count = i
    end

    if count == 0 then
        self:hide()
        return
    end

    -- Keep only what fits, then sort what is left
    for i = #list, count + 1, -1 do list[i] = nil end

    local mode    = (opts and opts.sort_mode) or self.settings.sort_mode or SortMode.Default
    local reverse = self.settings.sort_reverse
    if opts and opts.sort_reverse ~= nil then reverse = opts.sort_reverse end

    local grow_up = self.settings.grow_up and true or false

    if mode == SortMode.Default then
        -- First timer sits next to the anchor: top when growing down, bottom when growing up
        if grow_up then
            local n = #list
            for i = 1, math.floor(n / 2) do list[i], list[n - i + 1] = list[n - i + 1], list[i] end
        end
    else
        local items = {}
        for i, b in ipairs(list) do items[i] = { b = b, i = i } end

        table.sort(items, function(x, y)
            local a, b = x.b, y.b
            if mode == SortMode.CastOrder then
                local sa, sb = a.start_time or 0, b.start_time or 0
                if sa ~= sb then return sa < sb end
            elseif mode == SortMode.Target then
                local ta, tb = tostring(a.target or ''):lower(), tostring(b.target or ''):lower()
                if ta ~= tb then return ta < tb end
                if (a.remains or 0) ~= (b.remains or 0) then return (a.remains or 0) < (b.remains or 0) end
            else
                if (a.remains or 0) ~= (b.remains or 0) then return (a.remains or 0) < (b.remains or 0) end
            end
            -- Ties (same buff on two people) go by name so rows don't swap places every frame
            local na, nb = tostring(a.name or ''), tostring(b.name or '')
            if na ~= nb then return na < nb end
            return x.i < y.i
        end)

        for i, it in ipairs(items) do list[i] = it.b end

        if reverse then
            local n = #list
            for i = 1, math.floor(n / 2) do list[i], list[n - i + 1] = list[n - i + 1], list[i] end
        end
    end

    -- list[1] is now the top row on screen
    local anchor_x = self.settings.background.position_x
    local anchor_y = self.settings.background.position_y
    local total_h  = pad[2] + (row_h * count)
    local top_y    = grow_up and (anchor_y - total_h) or anchor_y

    self.bg.position_x = anchor_x
    self.bg.position_y = top_y
    self.bg.height = total_h
    self.bg.width = math.max(10, self.settings.bar_width + (self.settings.stretch or 0)) + pad[1] + pad[3]

    if not themed then
        yuna.area_window(self, anchor_x, top_y, self.bg.width, total_h)   -- (so VanaCore puts game menus over it)
    end

    if themed then
        -- The primitives stay hidden (the background keeps its size and place for Shift+drag)
        self.bg.visible = false
        self:hide_menu_bg()
        yuna.draw(self, look, base, list, count, anchor_x, top_y, self.bg.width, total_h + pad[4])
    end

    -- Test: the panel's outline, the most it can grow to (Max height) and its name, to help place it
    if self.preview then
        if self.preview.outline then
            local max_h = self.settings.max_height
            yuna.test_outline(anchor_x, top_y, self.bg.width, total_h, grow_up and (anchor_y - max_h) or anchor_y, max_h)
        end
        if self.preview.title then
            if themed then
                yuna.title(self, self.preview.title, anchor_x, top_y, look, base)
            else
                yuna.title(self, self.preview.title, anchor_x, top_y)
            end
        end
    end

    if themed then return end

    self:update_menu_bg()

    for i = 1, count do
        local t = self.timers[i]
        local b = list[i]

        t.name = b.name or "Error: No Name"
        t.duration = b.duration or 0
        t.remains = b.remains or 0
        t.mode = b.mode or TimerMode.RightToLeft
        t.key = b.key or nil
        t.icon_id = b.icon_id or -1

        t.blink = (b.blink == true)

        local slot = i - 1
        t.position_x = anchor_x + pad[1]
        t.position_y = top_y + pad[2] + (row_h * slot)

        t.active = true

        t:show()
        t:update()
    end
end
