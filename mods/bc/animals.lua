-- Wildlife. Prey notices you by sight, sound and scent (so the wind and
-- how you move matter); predators weigh up whether you are worth the risk.
local sim = bc.sim
bc.animals = {}

local DENSITY = tonumber(core.settings:get("bc_wildlife")) or 1.0
local GRAVITY = {x = 0, y = -9.81, z = 0}
local BLEED_PER_SECOND = 2
local recent_hunts = core.deserialize(bc.storage:get_string("recent_hunts")) or {}

-- A kill keeps its population slot during recovery, even after the carcass
-- has been butchered or its mapblock has unloaded. Everyone shares the list.
local function update_hunts(hunt)
	local previous = #recent_hunts
	for i = previous, 1, -1 do
		if recent_hunts[i].until_hour <= bc.clock then table.remove(recent_hunts, i) end
	end
	if hunt then recent_hunts[#recent_hunts + 1] = hunt end
	if hunt or previous ~= #recent_hunts then
		bc.storage:set_string("recent_hunts", #recent_hunts > 0 and core.serialize(recent_hunts) or "")
	end
end
update_hunts()

local function yaw_dir(yaw) return {x = -math.sin(yaw), y = 0, z = math.cos(yaw)} end

-- Is the ground a few steps ahead safe to walk onto?
local function ahead_ok(pos, yaw, dist)
	local d = yaw_dir(yaw)
	local p = {x = pos.x + d.x * dist, y = pos.y + 0.5, z = pos.z + d.z * dist}
	local node = core.get_node_or_nil(p)
	local def = node and core.registered_nodes[node.name]
	if not def then return false end
	if core.get_item_group(node.name, "tree") > 0 or core.get_item_group(node.name, "leaves") > 0 then return false end
	if def.walkable then
		local above = core.get_node_or_nil(vector.offset(p, 0, 1, 0))
		local head = above and core.registered_nodes[above.name]
		if not head or head.walkable then return false end
	end
	for dy = 0, 4 do
		local below = core.get_node_or_nil({x = p.x, y = p.y - dy, z = p.z})
		if not below then return false end
		local def = core.registered_nodes[below.name]
		if def and def.liquidtype ~= "none" then return false end
		if def and def.walkable then return true end
	end
	return false
end

local function pick_yaw(pos, want, dist)
	for _, off in ipairs({0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0, 3.1}) do
		if ahead_ok(pos, want + off, dist) then return want + off end
	end
	return want
end

local COVER_NODES = {"group:leaves", "bc:pine_tree", "bc:oak_tree", "bc:birch_tree"}
local BROWSE_SOILS = {["bc:dirt_grass"] = true, ["bc:dirt_dry_grass"] = true}

local function ground_at(x, z, y0)
	for y = y0 + 16, y0 - 24, -1 do
		local node = core.get_node_or_nil({x = x, y = y, z = z})
		if not node then return nil end
		local def = core.registered_nodes[node.name]
		if def and def.liquidtype ~= "none" then return nil end
		if def and def.walkable and core.get_item_group(node.name, "leaves") == 0 then
			if core.get_item_group(node.name, "soil") == 0 and node.name ~= "bc:sand"
					and node.name ~= "bc:snow_block" and node.name ~= "bc:gravel" then
				return nil
			end
			local a1 = core.get_node_or_nil({x = x, y = y + 1, z = z})
			local a2 = core.get_node_or_nil({x = x, y = y + 2, z = z})
			local function clear(n)
				local d = n and core.registered_nodes[n.name]
				return d and not d.walkable and d.liquidtype == "none"
			end
			if clear(a1) and clear(a2) then return {x = x, y = y + 0.6, z = z} end
			return nil
		end
	end
end

local function floor_at(pos)
	local p = vector.round(pos)
	local def = core.registered_nodes[core.get_node(p).name]
	if def and def.walkable then return p end
	return vector.offset(p, 0, -1, 0)
end

local WATER_NODES = {"group:bc_water", "bc:cattail"}

-- Local cover, browse and water around a ground position (0..1 each).
-- Only living wild canopy and standing trees count as cover, not cabins.
function bc.wildlife_habitat(pos)
	local floor = floor_at(pos)
	local cover_nodes, counts = core.find_nodes_in_area(
		vector.offset(floor, -3, 1, -3), vector.offset(floor, 3, 10, 3), COVER_NODES)
	local overhead = #core.find_nodes_in_area(
		vector.offset(floor, 0, 1, 0), vector.offset(floor, 0, 11, 0), {"group:leaves"}) > 0
		or #core.find_nodes_in_area(
			vector.offset(floor, -1, 2, -1), vector.offset(floor, 1, 11, 1), {"group:leaves"}) >= 4
	local pine = (counts["bc:pine_leaves"] or 0) + (counts["bc:pine_tree"] or 0)
	local oak = (counts["bc:oak_leaves"] or 0) + (counts["bc:oak_tree"] or 0)
	local cover = sim.clamp((#cover_nodes + pine * 0.25) / 44, 0, 1)
	if overhead then cover = math.max(cover, 0.7) end
	local flora = #core.find_nodes_in_area(
		vector.offset(floor, -4, -1, -4), vector.offset(floor, 4, 2, 4), {"group:flora"})
	local wet = #core.find_nodes_in_area(
		vector.offset(floor, -8, -3, -8), vector.offset(floor, 8, 2, 8), WATER_NODES)
	local grass = BROWSE_SOILS[core.get_node(floor).name] and 0.35 or 0
	return {
		cover = cover,
		browse = sim.clamp(grass + flora / 12, 0, 1),
		conifer = sim.clamp(pine / 24, 0, 1),
		oak = sim.clamp(oak / 24, 0, 1),
		water = sim.clamp(wet / 12, 0, 1),
	}
end

function bc.wildlife_habitat_weight(def, pos_or_hab, season)
	local pref = def.seasonal_habitat and def.seasonal_habitat[season or bc.season()]
	if not pref then return 1 end
	local hab = pos_or_hab.cover ~= nil and pos_or_hab or bc.wildlife_habitat(pos_or_hab)
	return sim.habitat_weight(pref, hab)
end

-- Does this animal notice that player? Returns noticed, by_scent_alone.
local function perceives(def, pos, player, dist)
	local st = bc.state(player)
	local ctrl = player:get_player_control()
	local ppos = player:get_pos()
	local pv = player:get_velocity()
	local moving = (pv.x * pv.x + pv.z * pv.z) > 0.3
	local upwind, downwind = false, false
	if bc.weather.wind >= 1.5 and dist > 0.5 then
		local to = vector.direction({x = ppos.x, y = 0, z = ppos.z}, {x = pos.x, y = 0, z = pos.z})
		local w = vector.normalize(bc.climate.wind_vector())
		local dot = to.x * w.x + to.z * w.z
		upwind, downwind = dot > 0.5, dot < -0.5
	end
	local o = {sneaking = ctrl.sneak, moving = moving, sprinting = st and st.sprinting,
		night = bc.is_night(), scent = def.predator and st and st.scent}
	local plain = sim.detect_multiplier(o)
	o.upwind, o.downwind = upwind, downwind
	local m = sim.detect_multiplier(o)
	-- Prey pick out a moving silhouette more easily. Stopping does not
	-- hide the smell of an upwind player.
	if not def.predator and not moving and not upwind then m = m * 0.72 end
	if dist > math.max(def.spook or 0, def.sight * m) then return false end
	local eye = {x = pos.x, y = pos.y + (def.box[5] or 1) * 0.8, z = pos.z}
	local seen = bc.clear_line(eye, {x = ppos.x, y = ppos.y + 1.3, z = ppos.z})
	if not seen then
		if moving and not ctrl.sneak and dist < def.sight * (o.sprinting and 0.85 or 0.35) then
			return true, false
		end
		-- scent still carries round a tree
		if upwind and dist < def.sight * 0.6 then return true, true end
		return false
	end
	return true, upwind and dist > def.sight * plain
end

-- In co-op a hidden player nearer the animal must not screen a visible one.
local function nearest_player(pos, range, def)
	local nearest, nearest_d, detected, detected_d, scent
	for _, player in ipairs(core.get_connected_players()) do
		local st = bc.state(player)
		if st and not st.dying then
			local d = vector.distance(pos, player:get_pos())
			if d <= range then
				if not nearest_d or d < nearest_d then nearest, nearest_d = player, d end
				if def and (not detected_d or d < detected_d) then
					local noticed, by_scent = perceives(def, pos, player, d)
					if noticed then detected, detected_d, scent = player, d, by_scent end
				end
			end
		end
	end
	if detected then return detected, detected_d, true, scent end
	return nearest, nearest_d, false
end

-- Luanti's server raycast can miss a rotated selection box, even through
-- its center. Give it the world-axis bounds of the mesh's current pose.
local function target_bounds(box, rotation)
	local low, high = vector.new(), vector.new() -- the feet are at the origin
	for _, x in ipairs({box[1], box[4]}) do
		for _, y in ipairs({box[2], box[5]}) do
			for _, z in ipairs({box[3], box[6]}) do
				local corner = vector.rotate({x = x, y = y, z = z}, rotation)
				low = vector.combine(low, corner, math.min)
				high = vector.combine(high, corner, math.max)
			end
		end
	end
	return {low.x, low.y, low.z, high.x, high.y, high.z}
end

local function face(self, yaw)
	if self.object_yaw == yaw then return end
	self.object_yaw = yaw
	self.object:set_yaw(yaw)
	-- Small changes while following a moving player do not need another
	-- full entity-properties packet. Refit once the turn reaches 4 degrees.
	if self.box_yaw and math.cos(yaw - self.box_yaw) > 0.9976 then return end
	self.box_yaw = yaw
	self.object:set_properties({selectionbox = target_bounds(self.def.target_box, {x = 0, y = yaw, z = 0})})
end

local function become_carcass(self, just_fell)
	local obj = self.object
	local def = self.def
	self.dead = true
	self.speed = 0
	obj:set_velocity({x = 0, y = 0, z = 0})
	obj:set_acceleration(GRAVITY)
	local half = (def.box[4] or 0.3)
	-- The living mesh stands on its origin. Its side extends below that
	-- origin after rotation, so lift it clear before changing the box.
	if just_fell then obj:set_pos(vector.offset(obj:get_pos(), 0, half, 0)) end
	local rotation = {x = 0, y = self.yaw or 0, z = math.pi / 2}
	obj:set_properties({
		collisionbox = {-0.3, -half, -0.3, 0.3, 0.1, 0.3},
		selectionbox = target_bounds(def.target_box, rotation),
		makes_footstep_sound = false,
		infotext = def.label .. " carcass\nRight-click with a knife to butcher",
	})
	obj:set_rotation(rotation)
end

local function die(self, killer, when)
	local def = self.def
	self.died = when or bc.clock
	if def.recovery and self.died + def.recovery > bc.clock then
		update_hunts({name = def.name, pos = self.object:get_pos(), until_hour = self.died + def.recovery})
	end
	self.parts = {}
	for _, part in ipairs(def.butcher) do
		local item, count, chance = part[1], part[2] or 1, part[3] or 1
		if math.random() <= chance then
			for _ = 1, count do self.parts[#self.parts + 1] = item end
		end
	end
	become_carcass(self, true)
	if killer and killer:is_player() then
		bc.objective(killer, "hunt")
		bc.hint(killer, "butcher")
	end
end

local function bleed(self, seconds, since)
	local remaining = self.hp / BLEED_PER_SECOND
	if seconds < remaining then
		self.hp = self.hp - seconds * BLEED_PER_SECOND
		return
	end
	-- If the mapblock was unloaded, the carcass dates from when the
	-- animal went down, even if the hunter returns much later.
	local when = since and math.min(bc.clock, since + remaining / bc.real_seconds(1)) or bc.clock
	self.hp = 0
	die(self, self.hunter and core.get_player_by_name(self.hunter), when)
end

local function attack(self, def, target, pos)
	local now = core.get_us_time()
	if self.attack_at and now - self.attack_at < def.cooldown * 1000000 then return end
	self.attack_at = now
	local st = bc.state(target)
	if not st then return end
	bc.damage(target, def.damage * (0.8 + math.random() * 0.4), def.cause)
	bc.sound("bc_growl", pos, 0.8, def.pitch and {pitch = def.pitch} or nil)
	local dir = vector.direction(pos, target:get_pos())
	local knock = def.knockback or 5
	target:add_velocity({x = dir.x * knock, y = def.defensive and 3.5 or 3, z = dir.z * knock})
	if bc.state(target) and not st.dying then
		if def.defensive then
			if math.random() < 0.35 and not st.v.aff.sprain then
				sim.add_affliction(st.v, "sprain")
				bc.toast(target, "The impact knocks you off your feet. You have sprained your ankle.")
			elseif math.random() < 0.25 and not st.v.aff.bleeding then
				sim.add_affliction(st.v, "bleeding")
				bc.toast(target, def.wound_text or "A heavy blow opens a gash. You are bleeding.")
				bc.hint(target, "bleeding")
			end
		elseif math.random() < 0.35 and not st.v.aff.bleeding then
			sim.add_affliction(st.v, "bleeding")
			bc.toast(target, "Teeth tear through to the flesh. You are bleeding.")
			bc.hint(target, "bleeding")
		end
	end
end

-- Relative activity governs both encounters and time spent resting between walks.
function bc.wildlife_activity(def, tod, season)
	local activity = bc.is_night(tod) and (def.night or 1) or (def.day or 1)
	if def.crepuscular and ((tod >= 0.19 and tod <= 0.30) or (tod >= 0.69 and tod <= 0.80)) then
		activity = 1.6
	end
	return activity * (def.seasons and def.seasons[season] or 1)
end

local function pick_wander_yaw(def, pos, season)
	local pref = def.seasonal_habitat and def.seasonal_habitat[season]
	if not pref then return pick_yaw(pos, math.random() * math.pi * 2, 2) end
	local base = math.random() * math.pi * 2
	local choices, total = {}, 0
	for i = 0, 3 do
		local yaw = base + i * (math.pi / 2)
		if ahead_ok(pos, yaw, 2.5) then
			local d = yaw_dir(yaw)
			local gx = math.floor(pos.x + d.x * 7 + 0.5)
			local gz = math.floor(pos.z + d.z * 7 + 0.5)
			local target = ground_at(gx, gz, math.floor(pos.y))
			local weight = 0.2
			if target and math.abs(target.y - pos.y) <= 4 then
				weight = bc.wildlife_habitat_weight(def, target, season)
			elseif not target and ahead_ok(pos, yaw, 5) then
				weight = bc.wildlife_habitat_weight(def, {x = gx, y = pos.y, z = gz}, season)
			end
			choices[#choices + 1] = {yaw = yaw, weight = weight}
			total = total + weight
		end
	end
	if #choices == 0 then return pick_yaw(pos, base, 2) end
	local r = math.random() * total
	for _, choice in ipairs(choices) do
		r = r - choice.weight
		if r <= 0 then return choice.yaw end
	end
	return choices[#choices].yaw
end

local function wander(self, pos)
	self.timer = (self.timer or 0) - 0.45
	if self.timer > 0 then return end
	local season = bc.season()
	if self.state == "walk" then
		self.state, self.speed = "idle", 0
		local activity = bc.wildlife_activity(self.def, core.get_timeofday(), season)
		self.timer = (2 + math.random() * 5) / activity
	else
		self.state = "walk"
		self.yaw = pick_wander_yaw(self.def, pos, season)
		self.speed = self.def.walk
		self.timer = 2 + math.random() * 4
	end
end

local function flee_from(self, pos, from, seconds)
	local away = vector.direction(from, pos)
	local want = core.dir_to_yaw({x = away.x, y = 0, z = away.z}) + (math.random() - 0.5) * 0.6
	self.yaw = pick_yaw(pos, want, 2.5)
	self.speed = self.def.run
	if self.state ~= "flee" and self.def.flush then
		self.object:add_velocity({x = 0, y = self.def.flush, z = 0})
	end
	self.state = "flee"
	self.flee_until = core.get_us_time() + (seconds or 6) * 1000000
end

local function herd_react(self, pos, from, mode)
	if not self.def.herd then return end
	local radius = mode == "flee" and 18 or 12
	for _, obj in ipairs(core.get_objects_inside_radius(pos, radius)) do
		local mate = obj:get_luaentity()
		if mate and mate ~= self and mate.def == self.def and not mate.dead then
			local mpos = obj:get_pos()
			if mode == "flee" and from then
				mate.provoked = nil
				flee_from(mate, mpos, from, 7 + math.random())
			elseif mode == "charge" and from and vector.distance(mpos, from) <= 16 then
				mate.provoked = true
			end
		end
	end
end

local function brain(self, def, pos)
	local now = core.get_us_time()
	local player, dist, noticed, by_scent = nearest_player(pos, def.sight * 2.5, def)

	if not player then
		-- nobody anywhere near for a while: stop existing rather than wander forever
		self.far_check = (self.far_check or 0) + 1
		if self.far_check >= 12 then
			self.far_check = 0
			if nearest_player(pos, 110) then
				self.lonely = 0
			else
				self.lonely = (self.lonely or 0) + 1
				if self.lonely > 5 then self.object:remove() return end
			end
		end
		if self.state == "flee" and now < (self.flee_until or 0) then return end
		if self.state ~= "walk" and self.state ~= "idle" then self.state, self.speed, self.timer = "idle", 0, 2 end
		wander(self, pos)
		return
	end
	self.lonely = 0
	local ppos = player:get_pos()

	if self.state == "flee" then
		if now < (self.flee_until or 0) then
			if not ahead_ok(pos, self.yaw, 2.5) then self.yaw = pick_yaw(pos, self.yaw, 2.5) end
			return
		end
		self.state, self.speed, self.timer = "idle", 0, 2
	end

	if def.defensive then
		if self.state == "chase" and not self.wounded and dist > (def.disengage or 18) then
			self.provoked = nil
			self.state, self.speed, self.timer = "idle", 0, 2
			return
		end
		if self.hp < def.hp * (def.flee_hp or 0.3) then
			self.provoked = nil
			flee_from(self, pos, ppos, 10)
			return
		end
		if not noticed and not self.provoked then
			if self.state == "chase" or self.state == "alert" or self.state == "wary" then
				self.state, self.speed, self.timer = "idle", 0, 2
			end
			wander(self, pos)
			return
		end
		local season = bc.season()
		local st = bc.state(player)
		local charge_range = (def.rut_charge and season == "Autumn") and def.rut_charge or def.charge_range
		local toward = core.dir_to_yaw(vector.direction(pos, {x = ppos.x, y = pos.y, z = ppos.z}))
		local rushed = st and st.sprinting and dist <= charge_range + 5
		local crowded = dist <= charge_range
		local first_sight = self.state ~= "alert" and self.state ~= "chase"
		local held_too_long = self.state == "alert" and dist <= charge_range + 4 and now >= (self.alert_until or 0)
		local near_campfire = (st and st.clim.near_fire)
			or core.find_node_near(ppos, 5, {"bc:campfire", "bc:hearth"}) ~= nil
		local fire_pause = near_campfire and not self.provoked
		local charge = (self.provoked or rushed or (crowded and not first_sight) or held_too_long) and not fire_pause
		if charge then
			if self.state ~= "chase" then
				bc.sound("bc_growl", pos, 0.7, {pitch = def.pitch or 0.65})
				if def.lore then bc.learn(player, def.lore) end
				if def.herd and (crowded or rushed or held_too_long) then herd_react(self, pos, ppos, "charge") end
			end
			self.state = "chase"
			self.yaw = toward
			if dist <= def.reach then
				self.speed = 0
				if bc.clear_line(vector.offset(pos, 0, def.box[5] * 0.8, 0), vector.offset(ppos, 0, 1.3, 0)) then
					attack(self, def, player, pos)
				end
			else
				self.speed = def.run
			end
		else
			if self.state ~= "alert" then
				self.alert_until = now + (crowded and 1.2 or (def.watch or 4)) * 1000000
				if dist <= charge_range + 4 and not fire_pause and (not self.warned_at or now - self.warned_at > 8000000) then
					self.warned_at = now
					bc.sound("bc_growl", pos, 0.55, {pitch = def.pitch or 0.65})
					if def.warn_text then bc.toast(player, def.warn_text) end
				end
			end
			self.state, self.speed = "alert", 0
			self.yaw = toward
		end
		return
	end

	if not def.predator then
		if noticed then
			local st = bc.state(player)
			if def.name == "deer" and bc.season() == "Winter"
					and st and not st.p.notes.winter_deer
					and bc.clear_line(vector.offset(pos, 0, def.box[5] * 0.8, 0), vector.offset(ppos, 0, 1.3, 0))
					and bc.wildlife_habitat(pos).cover >= 0.4 then
				bc.learn(player, "winter_deer")
			end
			if dist <= def.spook or st.sprinting or (self.state == "alert" and now >= self.alert_until) then
				if by_scent and player:get_player_control().sneak then bc.learn(player, "wind_scent") end
				flee_from(self, pos, ppos, def.escape + math.random() * 0.8)
			else
				if self.state ~= "alert" then self.alert_until = now + def.watch * 1000000 end
				self.state, self.speed = "alert", 0
				self.yaw = core.dir_to_yaw(vector.direction(pos, ppos))
			end
		elseif self.state == "alert" then
			self.state, self.speed, self.timer = "idle", 0, 2
		else
			wander(self, pos)
		end
		return
	end

	-- predators
	local season = bc.season()
	if not noticed and not self.provoked then
		if self.state == "chase" or self.state == "wary" then self.state, self.timer = "idle", 0 end
		wander(self, pos)
		if def.howl and bc.is_night() and math.random() < (season == "Winter" and 0.012 or 0.006) then
			bc.sound("bc_howl", pos, 1.0, {max_hear_distance = 90})
		end
		return
	end

	local st = bc.state(player)
	local toward = core.dir_to_yaw(vector.direction(pos, {x = ppos.x, y = pos.y, z = ppos.z}))
	local deterred = (st.clim.near_fire or player:get_wielded_item():get_name() == "bc:torch") and not def.fearless
	local bold, winter_press
	if def.territorial then
		bold = dist < def.territorial or self.provoked
	else
		local ordinary = bc.is_night() or st.v.condition < 50 or st.scent or self.provoked or dist < 5 or st.sleeping
		winter_press = season == "Winter" and not ordinary and (dist < 11 or st.v.condition < 70)
		bold = ordinary or winter_press
	end

	if self.hp < def.hp * 0.4 then
		flee_from(self, pos, ppos, 10)
	elseif deterred and bold then
		-- wants to, but will not come near the flame
		self.state = "wary"
		if dist < 9 then
			self.yaw = pick_yaw(pos, toward + math.pi, 2)
			self.speed = def.walk * 1.6
		else
			self.yaw, self.speed = toward, 0
		end
		if def.name == "wolf" then
			bc.learn(player, "fire_wolves")
			if winter_press then bc.learn(player, "winter_wolves") end
		end
	elseif bold then
		self.state = "chase"
		self.yaw = toward
		if dist <= def.reach then
			self.speed = 0
			if bc.clear_line(vector.offset(pos, 0, def.box[5] * 0.8, 0), vector.offset(ppos, 0, 1.3, 0)) then
				attack(self, def, player, pos)
			end
		else
			self.speed = def.run
		end
		if def.name == "wolf" and winter_press then bc.learn(player, "winter_wolves") end
		bc.hint(player, "predator")
	else
		-- watching from a distance
		self.state = "wary"
		self.yaw = toward
		self.speed = 0
		if dist < 8 then
			self.yaw = pick_yaw(pos, toward + math.pi, 2)
			self.speed = def.walk
		end
	end
end

local function on_step(self, dtime, moveresult)
	local obj = self.object
	local pos = obj:get_pos()
	if not pos then return end
	if self.dead then
		self.check = (self.check or 0) + dtime
		if self.check > 5 then
			self.check = 0
			if bc.clock - (self.died or bc.clock) > 24 then obj:remove() end
		end
		return
	end
	local def = self.def
	if self.wounded then
		bleed(self, dtime)
		if self.dead then
			bc.leave_print(self, self.print_sample or pos, pos, true)
			return
		end
	end
	self.print_timer = (self.print_timer or math.random()) - dtime
	if self.print_timer <= 0 then
		self.print_timer = self.wounded and 0.25 or 0.6 + math.random() * 0.2
		if self.print_sample and (self.wounded or (moveresult and moveresult.touching_ground)) then
			bc.leave_print(self, self.print_sample, pos)
		end
		self.print_sample = vector.new(pos)
	end

	self.think = (self.think or 0) - dtime
	if self.think <= 0 then
		self.think = 0.35 + math.random() * 0.2
		brain(self, def, pos)
		if not obj:get_pos() then return end
	end

	-- A one-block rise in the ground is hopped; anything taller, and trees
	-- (so nothing scrambles up into the canopy), is turned away from.
	local hop = false
	if (self.speed or 0) > 0 and moveresult and moveresult.collides then
		for _, col in ipairs(moveresult.collisions) do
			if col.type == "node" and col.axis ~= "y" then
				local np = col.node_pos
				local name = core.get_node(np).name
				local above = core.registered_nodes[core.get_node({x = np.x, y = np.y + 1, z = np.z}).name]
				if moveresult.touching_ground and np.y == math.floor(pos.y + 0.5)
						and core.get_item_group(name, "leaves") == 0 and core.get_item_group(name, "tree") == 0
						and above and not above.walkable then
					hop = true
				else
					self.blocked = (self.blocked or 0) + 1
				end
				break
			end
		end
		if (self.blocked or 0) > 3 then
			self.blocked = 0
			self.yaw = self.yaw + (math.random() < 0.5 and 1 or -1) * (1.2 + math.random())
		end
	end

	local vel = obj:get_velocity()
	local node = core.get_node_or_nil({x = pos.x, y = pos.y + 0.2, z = pos.z})
	local swimming = node and core.get_item_group(node.name, "liquid") > 0
	if swimming ~= self.swimming then
		self.swimming = swimming
		obj:set_acceleration(swimming and {x = 0, y = 4, z = 0} or GRAVITY)
	end
	local vy = vel.y
	if swimming then vy = sim.clamp(vy, -1, 1.2) end
	if hop and not swimming then vy = 5.4 end
	local speed, yaw = self.speed or 0, self.yaw or 0
	if self.wounded then speed = speed * 0.7 end
	obj:set_velocity({x = -math.sin(yaw) * speed, y = vy, z = math.cos(yaw) * speed})
	face(self, yaw)
end

local function on_punch(self, puncher, _, _, dir, damage)
	if self.dead then return true end
	local def = self.def
	local projectile = puncher and puncher:get_luaentity()
	if projectile and projectile.name ~= "bc:projectile" then projectile = nil end
	local attacker = puncher
	local weapon
	if projectile then
		attacker = projectile.owner and core.get_player_by_name(projectile.owner)
		weapon = projectile.item
	elseif attacker and attacker:is_player() then
		weapon = attacker:get_wielded_item():get_name()
	end
	local pos = self.object:get_pos()
	local new_wound = not self.wounded and (damage or 0) > 0 and
		((projectile and weapon == "bc:arrow") or (weapon and core.get_item_group(weapon, "bc_spear") > 0))
	if new_wound then self.wounded = true end
	if self.wounded and attacker and attacker:is_player() then self.hunter = attacker:get_player_name() end
	if projectile and weapon == "bc:arrow" then self.arrows = (self.arrows or 0) + 1 end
	self.hp = self.hp - (damage or 0)
	bc.sound("bc_hurt", pos, 0.5)
	if self.hp <= 0 then
		if self.wounded then bc.leave_print(self, self.print_sample or pos, pos, true) end
		die(self, attacker)
		return true
	end
	if dir then self.object:add_velocity({x = dir.x * 3, y = 2, z = dir.z * 3}) end
	local from = attacker and attacker:get_pos() or (dir and vector.subtract(pos, dir))
	if def.defensive then
		local hit_dist = from and vector.distance(pos, from) or 0
		local stampede = def.herd and from and hit_dist > (def.charge_hit_range or 15)
		if (self.hp < def.hp * (def.flee_hp or 0.3) or stampede) and from then
			self.provoked = nil
			flee_from(self, pos, from, 9)
			herd_react(self, pos, from, "flee")
			if def.herd and attacker and attacker:is_player() and def.lore then bc.learn(attacker, def.lore) end
		else
			self.provoked = true
			if from then herd_react(self, pos, from, "charge") end
			if attacker and attacker:is_player() and def.lore then bc.learn(attacker, def.lore) end
		end
	elseif def.predator then
		self.provoked = true
		if self.hp < def.hp * 0.4 and from then flee_from(self, pos, from, 10) end
	elseif from then
		flee_from(self, pos, from, 9)
	end
	if new_wound then
		self.print_sample, self.print_timer = vector.new(pos), 0
		bc.leave_print(self, pos, pos, true)
		if attacker and attacker:is_player() then bc.hint(attacker, "blood_trail") end
	end
	return true
end

local function on_rightclick(self, clicker)
	if not self.dead or not clicker or not clicker:is_player() then return end
	local st = bc.state(clicker)
	if not st then return end
	local stack = clicker:get_wielded_item()
	if core.get_item_group(stack:get_name(), "bc_knife") == 0 then
		bc.toast(clicker, "You need a knife or a sharp stone in hand to butcher this.")
		return
	end
	local now = core.get_us_time()
	if st.butcher_at and now - st.butcher_at < 450000 then return end
	st.butcher_at = now
	local item = table.remove(self.parts or {}, 1)
	if item then
		bc.give(clicker, item)
		if self.arrows then
			bc.give(clicker, "bc:arrow " .. self.arrows)
			bc.toast(clicker, self.arrows == 1 and "You recover your arrow." or "You recover the arrows.")
			self.arrows = nil
		end
		if self.hunter == clicker:get_player_name() then bc.objective(clicker, "hunt") end
		bc.exert(clicker, 5, 0.1)
		stack:add_wear(65535 / 140)
		clicker:set_wielded_item(stack)
		bc.sound("bc_butcher", self.object:get_pos(), 0.5)
	end
	if not self.parts or #self.parts == 0 then
		bc.toast(clicker, "There is nothing more worth taking.")
		self.object:remove()
	end
end

local function register_animal(name, def)
	def.name = name
	bc.animals[name] = def
	core.register_entity("bc:" .. name, {
		initial_properties = {
			physical = true,
			collide_with_objects = false,
			collisionbox = def.box,
			selectionbox = def.target_box,
			visual = "mesh",
			mesh = "bc_" .. name .. ".obj",
			textures = {"bc_" .. name .. ".png"},
			visual_size = {x = 1, y = 1, z = 1},
			stepheight = 0.55,
			hp_max = 1000,
			damage_texture_modifier = "^[brighten",
		},
		def = def,
		on_activate = function(self, staticdata, dtime_s)
			local data = staticdata ~= "" and core.deserialize(staticdata) or {}
			if (dtime_s or 0) > 900 and not data.dead and not data.wounded then
				self.object:remove()
				return
			end
			self.hp = data.hp or def.hp
			self.dead, self.parts, self.died = data.dead, data.parts, data.died
			self.wounded, self.hunter, self.arrows = data.wounded, data.hunter, data.arrows
			self.yaw = data.yaw or math.random() * math.pi * 2
			self.state, self.speed, self.timer = "idle", 0, math.random() * 3
			face(self, self.yaw)
			self.object:set_armor_groups({fleshy = 100})
			self.object:set_acceleration(GRAVITY)
			if self.dead then
				become_carcass(self)
			elseif self.wounded then
				self.state, self.speed = "flee", def.run
				self.flee_until = core.get_us_time() + 9000000
				bleed(self, dtime_s or 0, data.saved_at)
			end
			if self.dead and self.died and bc.clock - self.died > 24 then self.object:remove() end
		end,
		get_staticdata = function(self)
			return core.serialize({hp = self.hp, dead = self.dead, parts = self.parts, died = self.died,
				wounded = self.wounded, hunter = self.hunter, arrows = self.arrows,
				yaw = self.yaw, saved_at = self.wounded and bc.clock})
		end,
		on_step = on_step,
		on_punch = on_punch,
		on_rightclick = on_rightclick,
	})
end

register_animal("rabbit", {
	label = "Rabbit", hp = 4, walk = 1.2, run = 6.5, sight = 14,
	spook = 3.5, watch = 2.3, escape = 1.8, crepuscular = true,
	seasons = {Spring = 1.2, Summer = 1.1, Autumn = 1.0, Winter = 0.75},
	seasonal_habitat = {
		Spring = {open = 1.35, cover = 0.70, browse = 0.35},
		Summer = {open = 1.30, cover = 0.75, browse = 0.35},
		Autumn = {open = 1.00, cover = 1.05, browse = 0.20},
		Winter = {open = 0.45, cover = 1.55},
	},
	recovery = 4,
	box = {-0.2, 0, -0.2, 0.2, 0.4, 0.2},
	target_box = {-0.17, 0, -0.27, 0.17, 0.50, 0.27},
	butcher = {{"bc:meat_raw", 2}, {"bc:hide_raw", 1}, {"bc:bone", 1}},
	biomes = {forest = 1, grassland = 1.2, taiga = 0.8, snowy_taiga = 0.5, tundra = 0.4, scrubland = 0.6, desert = 0.2},
	group = {1, 2}, max = 4,
})
register_animal("grouse", {
	label = "Grouse", hp = 2, walk = 1.0, run = 5.5, sight = 9, flush = 6,
	spook = 2.5, watch = 3.2, escape = 1.6, night = 0.35,
	seasons = {Spring = 1.25, Summer = 1.0, Autumn = 1.0, Winter = 1.15},
	seasonal_habitat = {
		Spring = {open = 1.05, cover = 1.10, browse = 0.20},
		Summer = {open = 1.10, cover = 1.00, browse = 0.25},
		Autumn = {open = 0.85, cover = 1.20, browse = 0.20},
		Winter = {open = 0.55, cover = 1.45, conifer = 0.30},
	},
	recovery = 4,
	box = {-0.15, 0, -0.15, 0.15, 0.35, 0.15},
	target_box = {-0.15, 0, -0.26, 0.15, 0.39, 0.25},
	butcher = {{"bc:meat_raw", 1}, {"bc:feather", 4}},
	biomes = {taiga = 1, forest = 0.8, snowy_taiga = 0.8, tundra = 0.8, grassland = 0.6, scrubland = 0.4},
	group = {1, 3}, max = 4,
})
register_animal("deer", {
	label = "Deer", hp = 22, walk = 1.3, run = 8.5, sight = 22,
	spook = 6, watch = 2.6, escape = 3.3, crepuscular = true,
	seasons = {Spring = 1.0, Summer = 1.0, Autumn = 1.2, Winter = 0.95},
	seasonal_habitat = {
		Spring = {open = 1.55, cover = 0.45, browse = 0.45},
		Summer = {open = 1.65, cover = 0.40, browse = 0.50},
		Autumn = {open = 0.95, cover = 1.15, browse = 0.25, oak = 0.40},
		Winter = {open = 0.18, cover = 2.00, conifer = 0.40},
	},
	winter_cover_group = {2, 3},
	recovery = 12,
	box = {-0.4, 0, -0.4, 0.4, 1.3, 0.4},
	target_box = {-0.27, 0, -0.63, 0.27, 1.54, 0.92},
	butcher = {{"bc:meat_raw", 10}, {"bc:hide_raw", 3}, {"bc:fat", 2}, {"bc:sinew", 2}, {"bc:bone", 3}, {"bc:antler", 1, 0.5}},
	biomes = {forest = 1, taiga = 1, grassland = 0.8, snowy_taiga = 0.5, scrubland = 0.3},
	group = {1, 3}, max = 3,
})
register_animal("moose", {
	label = "Moose", hp = 52, walk = 1.4, run = 7.6, sight = 18,
	defensive = true, charge_range = 8.5, rut_charge = 10.5, disengage = 18,
	watch = 4.0, flee_hp = 0.28,
	damage = 20, reach = 2.4, cooldown = 1.7, knockback = 8, pitch = 0.65, cause = "moose",
	warn_text = "The moose squares up and lowers its head. Give it room.",
	wound_text = "Antlers catch you on the charge. You are bleeding.",
	lore = "moose_space",
	crepuscular = true,
	seasons = {Spring = 1.0, Summer = 1.0, Autumn = 1.35, Winter = 0.85},
	seasonal_habitat = {
		Spring = {open = 0.45, cover = 1.15, water = 1.10},
		Summer = {open = 0.40, cover = 1.00, water = 1.40},
		Autumn = {open = 0.65, cover = 1.25, water = 0.70},
		Winter = {open = 0.20, cover = 1.85, conifer = 0.45},
	},
	recovery = 24,
	box = {-0.48, 0, -0.48, 0.48, 1.75, 0.48},
	target_box = {-0.38, 0, -0.84, 0.38, 1.86, 1.24},
	butcher = {{"bc:meat_raw", 18}, {"bc:hide_raw", 5}, {"bc:fat", 3}, {"bc:sinew", 3}, {"bc:bone", 5}, {"bc:antler", 2}},
	biomes = {taiga = 0.35, forest = 0.25, snowy_taiga = 0.30, tundra = 0.12},
	group = {1, 1}, max = 1,
})
register_animal("bison", {
	label = "Bison", hp = 60, walk = 1.3, run = 7.4, sight = 20,
	defensive = true, herd = true, charge_range = 8.0, charge_hit_range = 15,
	disengage = 18, watch = 5.0, flee_hp = 0.30,
	damage = 24, reach = 2.5, cooldown = 1.8, knockback = 9, pitch = 0.55, cause = "bison",
	warn_text = "The bison plants its hooves and stares you down.",
	wound_text = "A horn catches you on the charge. You are bleeding.",
	lore = "bison_herd",
	seasons = {Spring = 1.05, Summer = 1.10, Autumn = 1.05, Winter = 0.85},
	seasonal_habitat = {
		Spring = {open = 1.60, cover = 0.15, browse = 0.60},
		Summer = {open = 1.65, cover = 0.15, browse = 0.60},
		Autumn = {open = 1.50, cover = 0.25, browse = 0.45},
		Winter = {open = 1.20, cover = 0.40, browse = 0.35},
	},
	recovery = 24,
	box = {-0.54, 0, -0.54, 0.54, 1.75, 0.54},
	target_box = {-0.45, 0, -0.92, 0.45, 1.78, 1.08},
	butcher = {{"bc:meat_raw", 20}, {"bc:hide_raw", 6}, {"bc:fat", 6}, {"bc:sinew", 4}, {"bc:bone", 5}},
	biomes = {grassland = 0.45, scrubland = 0.30},
	group = {2, 3}, max = 3,
})
register_animal("wolf", {
	label = "Wolf", hp = 18, walk = 1.6, run = 7.2, sight = 20, predator = true, howl = true,
	seasons = {Spring = 0.9, Summer = 0.8, Autumn = 1.1, Winter = 1.45},
	seasonal_habitat = {
		Winter = {open = 0.8, cover = 1.3},
	},
	damage = 10, reach = 1.9, cooldown = 1.4, cause = "wolf",
	box = {-0.33, 0, -0.33, 0.33, 0.85, 0.33},
	target_box = {-0.23, 0, -0.76, 0.23, 0.96, 0.8},
	butcher = {{"bc:meat_raw", 4}, {"bc:hide_raw", 2}, {"bc:bone", 2}, {"bc:sinew", 1}},
	biomes = {taiga = 0.45, snowy_taiga = 0.7, tundra = 0.6, forest = 0.2},
	group = {1, 3}, max = 3, night = 3, day = 0.4,
})
register_animal("bear", {
	label = "Bear", hp = 45, walk = 1.2, run = 7.0, sight = 12, predator = true, territorial = 7,
	seasons = {Winter = 0.05, Autumn = 1.8},
	seasonal_habitat = {
		Autumn = {open = 0.8, cover = 1.2, browse = 0.3, oak = 0.3},
	},
	damage = 22, reach = 2.3, cooldown = 1.8, cause = "bear",
	box = {-0.55, 0, -0.55, 0.55, 1.25, 0.55},
	target_box = {-0.42, 0, -0.72, 0.42, 1.26, 1.08},
	butcher = {{"bc:meat_raw", 14}, {"bc:hide_raw", 5}, {"bc:fat", 5}, {"bc:bone", 4}, {"bc:sinew", 2}},
	biomes = {taiga = 0.1, forest = 0.08, snowy_taiga = 0.07},
	group = {1, 1}, max = 1,
})

-- ---------------------------------------------------------------------
-- Spawning: animals appear out of sight, in country that suits them.
-- ---------------------------------------------------------------------
local function count_near(pos, radius)
	local total, by = 0, {}
	for _, hunt in ipairs(recent_hunts) do
		if hunt.until_hour > bc.clock and vector.distance(pos, hunt.pos) <= radius then
			total = total + 1
			by[hunt.name] = (by[hunt.name] or 0) + 1
		end
	end
	for _, obj in ipairs(core.get_objects_inside_radius(pos, radius)) do
		local e = obj:get_luaentity()
		if e and e.def and bc.animals[e.def.name] and not e.dead then
			total = total + 1
			by[e.def.name] = (by[e.def.name] or 0) + 1
		end
	end
	return total, by
end

function bc.spawn_animal(name, pos)
	return core.add_entity(pos, "bc:" .. name)
end

local function out_of_view(spot, players)
	local target = vector.offset(spot, 0, 0.8, 0)
	for _, player in ipairs(players) do
		local pos = player:get_pos()
		local dist = vector.distance(pos, spot)
		if dist < 26 then return false end
		if dist < 75 then
			local eye = vector.offset(pos, 0, player:get_properties().eye_height or 1.6, 0)
			if vector.dot(player:get_look_dir(), vector.direction(eye, target)) > 0.45
					and bc.clear_line(eye, target) then return false end
		end
	end
	return true
end

function bc.wildlife_spawn_weight(def, spot, tod, season, hab)
	local biome = bc.biome_at(spot)
	local base = def.biomes[biome]
	if not base then return 0 end
	season = season or bc.season()
	return base * bc.wildlife_activity(def, tod or core.get_timeofday(), season)
		* bc.wildlife_habitat_weight(def, hab or spot, season)
end

local function choose_encounter(spots, by, players)
	local tod, season = core.get_timeofday(), bc.season()
	local pool, sum = {}, 0
	for _, spot in ipairs(spots) do
		local hab = bc.wildlife_habitat(spot)
		-- In a shared camp, a second player's spawn roll also respects a new
		-- arrival's two-day grace period.
		local grace = false
		for _, player in ipairs(players) do
			local st = bc.state(player)
			if st and bc.clock - st.p.born < 48 and vector.distance(player:get_pos(), spot) < 75 then grace = true end
		end
		for name, def in pairs(bc.animals) do
			if (by[name] or 0) < def.max and not (grace and def.predator) then
				local weight = bc.wildlife_spawn_weight(def, spot, tod, season, hab)
				if weight > 0 then
					pool[#pool + 1] = {def = def, spot = spot, hab = hab, weight = weight}
					sum = sum + weight
				end
			end
		end
	end
	table.sort(pool, function(a, b)
		if a.def.name ~= b.def.name then return a.def.name < b.def.name end
		if a.spot.x ~= b.spot.x then return a.spot.x < b.spot.x end
		return a.spot.z < b.spot.z
	end)
	local r = math.random() * math.max(sum, 1.5 * #spots)
	for _, entry in ipairs(pool) do
		r = r - entry.weight
		if r <= 0 then return entry.def, entry.spot, entry.hab end
	end
end

function bc.populate_wildlife(player, players)
	local ppos = player:get_pos()
	local total, by = count_near(ppos, 75)
	local capacity = math.ceil(7 * DENSITY) - total
	if capacity <= 0 then return end
	-- Sample up to three distinct out-of-view spots so species settle in
	-- seasonally suitable cover or clearings while keeping one encounter roll.
	local spots = {}
	for _ = 1, 6 do
		local a, d = math.random() * math.pi * 2, 29 + math.random() * 19
		local x, z = math.floor(ppos.x + math.cos(a) * d), math.floor(ppos.z + math.sin(a) * d)
		local spot = ground_at(x, z, math.floor(ppos.y))
		if spot and out_of_view(spot, players) then
			local dup = false
			for _, prev in ipairs(spots) do
				if vector.equals(prev, spot) then dup = true; break end
			end
			if not dup then
				spots[#spots + 1] = spot
				if #spots >= 3 then break end
			end
		end
	end
	if #spots == 0 then return end
	local def, spot, hab = choose_encounter(spots, by, players)
	if not def then return end
	local group = (bc.season() == "Winter" and def.winter_cover_group and hab.cover >= 0.5)
		and def.winter_cover_group or def.group
	local count = math.min(math.random(group[1], group[2]), def.max - (by[def.name] or 0), capacity)
	bc.spawn_animal(def.name, spot)
	for i = 2, count do
		local place = ground_at(spot.x + math.random(-3, 3), spot.z + math.random(-3, 3), math.floor(spot.y))
		if place and not vector.equals(place, spot) and out_of_view(place, players) then
			bc.spawn_animal(def.name, place)
		end
	end
end

local spawn_timer = 0
core.register_globalstep(function(dtime)
	spawn_timer = spawn_timer + dtime
	if spawn_timer < 9 then return end
	spawn_timer = 0
	update_hunts()
	if DENSITY <= 0 then return end
	local players = core.get_connected_players()
	for _, player in ipairs(players) do
		if math.random() < 0.6 * DENSITY then bc.populate_wildlife(player, players) end
	end
end)
