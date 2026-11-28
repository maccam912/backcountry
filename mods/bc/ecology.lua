-- Small places and signs that reward a second look in the woods.
bc.lore.berry_cuttings = {"A berry patch of your own",
	"A picked bush gives one cutting before its next crop. A trimmed bush takes longer to fruit. Plant the tip in sunlit soil and give it a mild day to root."}
bc.lore.nurse_log = {"Under the moss",
	"Worms shelter under mossy logs. Warm rain brings more of them to the surface. Leave a turned log alone for two days and its little colony returns."}
bc.lore.bracket_tinder = {"Shelf tinder",
	"A blade lifts the dry inner layer from the shelves on a mossy log. The soft brown fibres catch a spark about as readily as beard lichen."}

core.register_craftitem("bc:tinder_conk", {
	description = "Bracket Tinder\nSoft fibres from inside a woody fungus. Takes a spark.",
	inventory_image = "bc_tinder_conk.png",
	groups = {bc_tinder = 2},
	_bc_tinder = "lichen",
	_bc_weight = 0.04,
})

local log_box = {
	{-0.48, -0.5, -0.16, 0.46, -0.18, 0.16},
	{-0.43, -0.46, -0.20, 0.39, -0.25, 0.20},
	{-0.31, -0.20, -0.11, 0.34, -0.14, 0.12},
	{0.10, -0.40, 0.10, 0.22, -0.25, 0.29},
}

for _, spent in ipairs({false, true}) do
	local id = spent and "bc:nurse_log_turned" or "bc:nurse_log"
	local boxes = table.copy(log_box)
	if not spent then
		-- The pale ledges on the shadowed face are the pickable brackets.
		boxes[#boxes + 1] = {-0.36, -0.32, -0.29, -0.12, -0.26, -0.13}
		boxes[#boxes + 1] = {-0.15, -0.38, -0.26, 0.06, -0.33, -0.14}
	end
	local moss = spent and "bc_log_bark.png" or "bc_log_moss.png"
	core.register_node(id, {
		description = spent and "Turned Log" or "Mossy Log\nLook underneath, or use a knife on the bracket fungus.",
		drawtype = "nodebox",
		tiles = {moss, "bc_log_bark.png", "bc_oak_trunk_top.png", "bc_oak_trunk_top.png",
			"bc_log_bark.png", spent and "bc_log_bark.png" or "bc_log_brackets.png"},
		node_box = {type = "fixed", fixed = boxes},
		paramtype = "light",
		paramtype2 = "facedir",
		sunlight_propagates = true,
		is_ground_content = false,
		groups = {choppy = 2, attached_node = 1, flammable = 2, not_in_creative_inventory = 1},
		sounds = bc.snd.wood,
		drop = "bc:stick 3",
		on_rightclick = function(pos, node, player, stack)
			if not player or not player:is_player() then return stack end
			if spent then
				bc.toast(player, "Pale wood shows where it was turned. Give it a couple of days.")
				return stack
			end
			if core.is_protected(pos, player:get_player_name()) then
				core.record_protection_violation(pos, player:get_player_name())
				return stack
			end
			if core.get_node(pos).name ~= id then return stack end
			core.swap_node(pos, {name = "bc:nurse_log_turned", param2 = node.param2})
			core.get_meta(pos):set_float("ready", bc.clock + 48)
			core.get_node_timer(pos):start(bc.real_seconds(2))
			if core.get_item_group(stack:get_name(), "bc_knife") > 0 then
				stack:add_wear(bc.CRAFT_WEAR)
				player:set_wielded_item(stack)
				bc.give(player, "bc:tinder_conk 2")
				bc.learn(player, "bracket_tinder")
			else
				local air, _, humidity = bc.climate.air(pos)
				local rainy = bc.climate.precip(pos, air, humidity) == "rain"
				bc.give(player, rainy and "bc:worm 3" or "bc:worm")
				bc.toast(player, rainy and "Three earthworms wriggle through the wet moss." or "An earthworm curls under the log.")
				bc.learn(player, "nurse_log")
			end
			bc.sound("bc_dig_wood", pos, 0.4)
			return player:get_wielded_item()
		end,
		on_timer = spent and function(pos)
			if bc.clock < core.get_meta(pos):get_float("ready") then return true end
			local node = core.get_node(pos)
			core.swap_node(pos, {name = "bc:nurse_log", param2 = node.param2})
			return false
		end or nil,
	})
end

-- Prints belong to animals that actually crossed this patch of ground.
-- They are short-lived objects so snow, plants and players' builds keep
-- their nodes and metadata. Blood signs get a separate budget so passing
-- wildlife cannot erase a hunt between the hit and the carcass.
local tracks = {
	rabbit = {"Rabbit bounds", "The long hind feet land ahead of two small forefeet."},
	deer = {"Deer slots", "Two pointed halves press together in each print."},
	moose = {"Moose slots", "Long, splayed hooves sink deep, with two dewclaws pressed behind."},
	bison = {"Bison tracks", "Broad, rounded hooves churn wide, heavy prints across open ground."},
	grouse = {"Grouse steps", "Three long toes spread from a light, narrow heel."},
	wolf = {"Wolf pads", "Four toes and a compact pad leave a straight trail."},
	bear = {"Bear prints", "Five toes spread across the edge of a broad, heavy pad."},
}
for animal, sign in pairs(tracks) do
	bc.lore["track_" .. animal] = {sign[1], sign[2] .. " The sharpest edges are the freshest."}
end
bc.lore.all_tracks = {"An eye for tracks",
	"Rabbit, grouse, deer, moose, bison, wolf and bear. You have read the tracks of every animal in this country."}

local occupied = {}
local print_ring = {refs = {}, next = 1, max = 160}
local blood_ring = {refs = {}, next = 1, max = 256}

local function grassy_surface(name)
	return name == "air" or core.get_item_group(name, "flora") > 0
end

local function still_visible(self)
	if bc.clock - self.born > self.life then return false end
	local floor = core.get_node_or_nil(self.ground)
	local surface = core.get_node_or_nil(vector.offset(self.ground, 0, 1, 0))
	if not floor or floor.name ~= self.floor or not surface then return false end
	if self.surface == "bc:snow" then return surface.name == self.surface end
	if not self.blood then return grassy_surface(surface.name) end
	local def = core.registered_nodes[surface.name]
	return def and not def.walkable and def.liquidtype == "none" and surface.name ~= "bc:snow"
end

local quarters = {"ahead", "to your right", "behind you", "to your left"}
local function relative_bearing(player, direction)
	local turn = math.atan2(direction.x, direction.z) + player:get_look_horizontal()
	return quarters[math.floor(turn / (math.pi / 2) + 0.5) % 4 + 1]
end

local function inspect(self, player)
	if not player or not player:is_player() then return end
	if not still_visible(self) then self.object:remove() return end
	local age = bc.clock - self.born
	local edge = age < self.life / 3 and "Fresh, sharp edges" or "Older, softening edges"
	local sign = self.blood and ("Blood beside " .. tracks[self.animal][1]:lower()) or tracks[self.animal][1]
	local stride = self.running and "Running " or "Heading "
	local relative = relative_bearing(player, core.yaw_to_dir(self.data.yaw))
	bc.toast(player, sign .. ". " .. edge .. ". " .. stride .. self.direction .. " (" .. relative .. ").")
	if bc.learn(player, "track_" .. self.animal) then
		local notes, all = bc.state(player).p.notes, true
		for animal in pairs(tracks) do
			if not notes["track_" .. animal] then all = false; break end
		end
		if all then bc.learn(player, "all_tracks") end
	end
	if self.animal == "deer" and bc.season() == "Winter"
			and not bc.state(player).p.notes.winter_deer
			and bc.wildlife_habitat(self.object:get_pos()).cover >= 0.4 then
		bc.learn(player, "winter_deer")
	end
end

core.register_entity("bc:trail_print", {
	initial_properties = {
		physical = false, collide_with_objects = false, static_save = false,
		visual = "mesh", mesh = "bc_trail_print.obj", textures = {"bc_track_deer.png"},
		selectionbox = {-0.34, 0, -0.42, 0.34, 0.09, 0.42},
		pointable = true,
	},
	on_activate = function(self, data)
		local d = core.deserialize(data)
		if not d or not tracks[d.animal] then self.object:remove() return end
		self.animal, self.direction, self.life, self.ground = d.animal, d.direction, d.life, d.ground
		self.running = d.running
		self.born, self.floor, self.surface, self.blood = d.born or bc.clock, d.floor, d.surface, d.blood
		if bc.clock - self.born > self.life then self.object:remove() return end
		d.born = self.born
		self.data = d
		self.object:set_yaw(d.yaw)
		local tex = "bc_track_" .. d.animal .. ".png"
		self.object:set_properties({textures = {d.blood and (tex .. "^bc_track_blood.png") or tex},
			static_save = d.blood == true,
			infotext = (d.blood and ("Bloody " .. d.animal .. " tracks") or tracks[d.animal][1]) .. "\nInspect the prints"})
		self.object:set_armor_groups({immortal = 1})
		self.key = core.hash_node_position(self.ground)
		occupied[self.key] = self.object
		-- Distance between settlements cannot multiply the server-wide budget.
		-- New trails take the oldest slot, even when every slot is in use.
		local ring = d.blood and blood_ring or print_ring
		local old = ring.refs[ring.next]
		if old and old:get_pos() then old:remove() end
		ring.refs[ring.next] = self.object
		ring.next = ring.next % ring.max + 1
	end,
	get_staticdata = function(self) return core.serialize(self.data) end,
	on_deactivate = function(self)
		if self.key and occupied[self.key] == self.object then occupied[self.key] = nil end
	end,
	on_punch = function(self, player) inspect(self, player) return true end,
	on_rightclick = inspect,
})

-- Listen for movement the animal actually made between physics samples.
-- Trees and leaves carry these sounds; a ridge or a cabin wall blocks them.
local game_sounds = {
	deer = {range = 32, text = "Hoofsteps", sound = "bc_step_dirt"},
	moose = {range = 40, text = "Heavy crashing steps", sound = "bc_step_dirt"},
	bison = {range = 42, text = "Heavy hooves", sound = "bc_step_dirt"},
	rabbit = {range = 16, text = "A light scuffle", sound = "bc_step_grass"},
	grouse = {range = 16, text = "A scratching rustle", sound = "bc_dig_leaves"},
}

local function carries_sound(ear, source)
	for pt in core.raycast(ear, source, false, false) do
		local node = core.registered_nodes[core.get_node(pt.under).name]
		if not node or (node.walkable and not node.groups.tree and not node.groups.leaves) then return false end
	end
	return true
end

function bc.hunt.game_sound(pos, muffled)
	local now = core.get_us_time()
	local ear = vector.offset(pos, 0, 1.3, 0)
	local best, source, best_level
	for _, obj in ipairs(core.get_objects_inside_radius(pos, 42)) do
		local e = obj:get_luaentity()
		local call = e and e.def and game_sounds[e.def.name]
		if call and not e.dead and e.rustled_at and now - e.rustled_at < 1200000 then
			local at = obj:get_pos()
			local loud = e.state == "flee" or e.state == "chase"
			local range = call.range * (loud and 1 or 0.8) * (muffled and 0.65 or 1)
			local level = 1 - vector.distance(pos, at) / range
			if level > (best_level or 0) and carries_sound(ear, vector.offset(at, 0, 0.3, 0)) then
				best, source, best_level = call, at, level
			end
		end
	end
	return best, source
end

local function listen(player)
	local st = bc.state(player)
	if not st then return end
	local indoors = st.clim.shelter and st.clim.shelter.enclosed
	if st.sleeping or st.dying or indoors or not player:get_player_control().sneak
			or vector.length(player:get_velocity()) > 0.25 then
		st.listening_from = nil
		return
	end
	local now, pos = core.get_us_time(), player:get_pos()
	local from = st.listening_from
	st.listening_from = pos
	if not from or vector.distance(pos, from) > 0.3 or now < (st.next_game_sound or 0) then return end
	-- A bearing queued behind journal messages could point to long-gone game.
	if st.toast_left or (st.toasts and #st.toasts > 0) then return end
	local muffled = bc.weather.wind >= 6 or (st.clim.precip_kind == "rain" and (st.clim.precip or 0) > 0)
	local call, at = bc.hunt.game_sound(pos, muffled)
	if not call then return end
	st.next_game_sound = now + 12000000
	bc.sound(call.sound, at, 0.6, {to_player = st.name, max_hear_distance = call.range})
	local direction = vector.subtract(at, pos)
	bc.toast(player, call.text .. " " .. relative_bearing(player, direction) .. " (" .. bc.compass(direction) .. ").")
end

-- Age signs together instead of giving each footprint a per-frame callback.
local sweep = 0
core.register_globalstep(function(dt)
	sweep = sweep + dt
	if sweep < 3 then return end
	sweep = 0
	for _, ring in ipairs({print_ring, blood_ring}) do
		for i, ref in pairs(ring.refs) do
			local sign = ref:get_luaentity()
			if not sign then ring.refs[i] = nil
			elseif not still_visible(sign) then ref:remove() end
		end
	end
	for _, player in ipairs(core.get_connected_players()) do listen(player) end
end)

local function blood_surface(pos)
	-- Follow the actual surface, including rock, shallow snow and the
	-- ground under tufts. Allow a little distance during a running hop.
	for pt in core.raycast(vector.offset(pos, 0, 0.35, 0), vector.offset(pos, 0, -2.5, 0), false, true) do
		local name = core.get_node(pt.under).name
		local def = core.registered_nodes[name]
		if not def or def.liquidtype ~= "none" then return end
		if def.walkable or name == "bc:snow" then
			if pt.intersection_normal.y == 1 then
				local ground = name == "bc:snow" and vector.offset(pt.under, 0, -1, 0) or pt.under
				return ground, core.get_node(ground).name, pt.intersection_point.y + 0.02
			end
			return
		end
	end
end

function bc.leave_print(self, previous, pos, force)
	-- Read the movement the physics engine allowed. The velocity an animal
	-- asks for may point straight into a wall, and cannot establish a trail.
	local dx, dz = pos.x - previous.x, pos.z - previous.z
	local moved = dx * dx + dz * dz
	if not force and (moved < 0.09 or moved > 20 * 20) then return end
	if not force and game_sounds[self.def.name] then self.rustled_at = core.get_us_time() end
	if not force and self.last_print and bc.hdist(self.last_print, pos) < self.print_spacing then return end
	local ground, floor, height
	if self.wounded then
		ground, floor, height = blood_surface(pos)
		if not ground then return end
	else
		ground = vector.round(vector.offset(pos, 0, -0.4, 0))
		floor = core.get_node(ground).name
		if core.get_item_group(floor, "soil") == 0 and floor ~= "bc:sand"
				and floor ~= "bc:gravel" and floor ~= "bc:snow_block" then return end
	end
	local other = occupied[core.hash_node_position(ground)]
	if other and other:get_pos() then
		if not self.wounded or other:get_luaentity().blood then return end
		other:remove()
	end
	local surface = core.get_node(vector.offset(ground, 0, 1, 0)).name
	if not self.wounded and surface ~= "bc:snow" and not grassy_surface(surface) then return end
	height = height or ground.y + (surface == "bc:snow" and 0.77 or 0.52)
	local snow = surface == "bc:snow" or floor == "bc:snow_block" or floor == "bc:dirt_snow"
	local heading = moved >= 0.09 and {x = dx, y = 0, z = dz} or core.yaw_to_dir(self.yaw or 0)
	local at = {x = pos.x, y = height, z = pos.z}
	local running = self.state == "flee" or self.state == "chase"
	local obj = core.add_entity(at, "bc:trail_print",
		core.serialize({animal = self.def.name, direction = bc.compass(heading),
			yaw = core.dir_to_yaw(heading), blood = self.wounded, life = self.wounded and 24 or snow and 2.5 or 1.5,
			ground = ground, floor = floor, surface = surface, running = running}))
	if not obj then return end
	self.last_print = vector.new(pos)
	self.print_spacing = self.wounded and 2 or (running and 4 or 2.5) + math.random()
	if self.wounded then return end
	self.prints = self.prints or {}
	self.prints[#self.prints + 1] = obj
	if #self.prints > 12 then
		local old = table.remove(self.prints, 1)
		if old:get_pos() then old:remove() end
	end
end
