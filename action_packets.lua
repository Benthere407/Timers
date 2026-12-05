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

-- Performance: the packet used to be converted with packet:totable() once for every field
-- read (~25 per target), so an AoE hitting 10 targets made ~120 throwaway 200+ entry tables.
-- It is now converted once; callers that already have the table pass it as 'bytes'.
function ParseActionPacket(packet, bytes)
    local retval = {}
    if string.byte(packet) ~= 0x28 then return retval end

    local b = bytes or packet:totable()
    local unpack_be = ashita.bits.unpack_be

    retval['size'] = unpack_be(b, 32, 8)
    retval['actor_id'] = unpack_be(b, 40, 32)
    retval['target_count'] = unpack_be(b, 72, 10)
    retval['type'] = unpack_be(b, 82, 4)
    retval['param'] = unpack_be(b, 86, 16)
    retval['unknown'] = unpack_be(b, 102, 16)
    retval['recast'] = unpack_be(b, 118, 32)
    retval['targets'] = {}

    local offset = 150
    for i = 1, retval.target_count do
        local target = {}
        target['offset_start']                   = offset
        target['id']                             = unpack_be(b, offset,     32)
        target['action_count']                   = unpack_be(b, offset+32,   4)
        target['actions'] = {}
        offset = offset + 36
        for n = 1, target.action_count do
            local action = {}
            action['offset_start']               = offset
            action['reaction']                   = unpack_be(b, offset,     5)
            action['animation']                  = unpack_be(b, offset+5,  11)
            action['effect']                     = unpack_be(b, offset+16,  5)
            action['stagger']                    = unpack_be(b, offset+21,  6)
            action['param']                      = unpack_be(b, offset+27, 17)
            action['message']                    = unpack_be(b, offset+44, 10)
            action['unknown']                    = unpack_be(b, offset+54, 31)

            action['has_add_effect']             = unpack_be(b, offset+85,  1)
            action['has_add_effect']             = action.has_add_effect == 1
            offset = offset + 86
            if action.has_add_effect then
                action['add_effect_animation']   = unpack_be(b, offset,     6)
                action['add_effect_effect']      = unpack_be(b, offset+6,   4)
                action['add_effect_param']       = unpack_be(b, offset+10, 17)
                action['add_effect_message']     = unpack_be(b, offset+27, 10)
                offset = offset + 37
            end
            action['has_spike_effect']           = unpack_be(b, offset,     1)
            action['has_spike_effect']           = action.has_spike_effect == 1
            offset = offset + 1
            if action.has_spike_effect then
                action['spike_effect_animation'] = unpack_be(b, offset,     6)
                action['spike_effect_effect']    = unpack_be(b, offset+6,   4)
                action['spike_effect_param']     = unpack_be(b, offset+10, 14)
                action['spike_effect_message']   = unpack_be(b, offset+24, 10)
                offset = offset + 34
            end
            action['offset_end']                 = offset
            table.insert(target['actions'], action)
        end
        target['offset_end'] = offset
        table.insert(retval['targets'], target)
    end

    return retval
end

-- The actor's server id, read without parsing the rest of the packet (same field as above)
function ActionPacketActor(bytes)
    return ashita.bits.unpack_be(bytes, 40, 32)
end