--!strict
-- Control-group strip (bottom-left, 1-5): each slot shows the saved group's main unit and head count.
-- Click recalls it (double click centres the camera), Ctrl+click saves the current selection.
-- The keys themselves (digit / Ctrl+digit) are the input controller's; this is the mouse side.
-- The strip ends with the Fighters-only toggle (on by default): box-select and double-click then skip miners (Selection.fightersOnly).

local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Selection = require(script.Parent.Parent.Selection)
local Descriptions = require(script.Parent.Descriptions)
local Orders = require(script.Parent.Parent.Input.Orders)
local Fx = require(script.Parent.Fx)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Slot = ImageButton & { Icon: ImageLabel, Empty: TextLabel, CountLabel: TextLabel, Key: TextLabel }
type Toggle = ImageButton & { Pip: Frame, Caption: TextLabel, State: TextLabel }

local DOUBLE = 0.4 -- s between two clicks that centre the camera

local Groups = {}

function Groups.start(ctx: Ctx.Ctx): () -> ()
	local strip = ctx.main.Groups
	local slots: { Slot } = {}
	local shown: { [number]: string } = {} -- last picture key per slot, to skip redundant writes
	local lastClick = { n = 0, time = 0.0 }
	for i = 1, 5 do
		slots[i] = strip["Group" .. i]
	end

	local function alive(n: number): { number }
		local live = {}
		for _, id in Selection.groups[n] or {} do
			local part = ctx.units:FindFirstChild(tostring(id))
			if part and part:GetAttribute("State") ~= "Dead" then
				table.insert(live, id)
			end
		end
		return live
	end

	local function refresh()
		for i, slot in slots do
			local live = alive(i)
			local best, bestCount = "", 0
			local counts: { [string]: number } = {}
			for _, id in live do
				local part = ctx.units:FindFirstChild(tostring(id))
				local typeId = if part then tostring(part:GetAttribute("TypeId")) else ""
				counts[typeId] = (counts[typeId] or 0) + 1
				if counts[typeId] > bestCount then
					best, bestCount = typeId, counts[typeId]
				end
			end
			local key = if #live > 0 then "icon_unit_" .. best else ""
			if shown[i] ~= key then
				shown[i] = key
				ctx.setIcon(slot.Icon, if key ~= "" then key else nil)
			end
			slot.Empty.Visible = #live == 0
			slot.CountLabel.Visible = #live > 0
			slot.CountLabel.Text = tostring(#live)
			Theme.setState(slot, if #live > 0 then "Normal" else "Disabled")
		end
	end

	local function recall(n: number)
		local live = alive(n)
		if #live == 0 then
			ctx.toast(`Group {n} is empty: select units, then Ctrl+click or Ctrl+{n}`, true)
			return
		end
		Selection.set(live)
		local now = os.clock()
		if lastClick.n == n and now - lastClick.time < DOUBLE then
			local sum = Vector3.zero
			for _, id in live do
				local part = ctx.units:FindFirstChild(tostring(id))
				if part and part:IsA("BasePart") then
					sum += part.Position
				end
			end
			local c = sum / #live
			local cam = Workspace.CurrentCamera
			if cam then
				cam:SetAttribute("FocusRequest", Vector3.new(c.X, 0, c.Z))
			end
		end
		lastClick.n, lastClick.time = n, now
	end

	for i, slot in slots do
		ctx.click(slot, function()
			local ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			if ctrl then
				local own = Orders.ownUnits(ctx.teamId)
				Selection.saveGroup(i, own)
				Fx.flash(slot)
				Fx.pulse(slot)
				ctx.toast(if #own > 0 then `Group {i} saved ({#own})` else `Group {i} cleared`)
			else
				recall(i)
				Fx.pulse(slot, 0.08)
			end
		end)
		ctx.tip(slot, function()
			return { title = `Group {i}`, text = "Click to select this group; click twice to look at it.\nCtrl+click saves the current selection here.\nKeys: " .. i .. " recalls, Ctrl+" .. i .. " saves." }
		end)
		slot.Key.Visible = not ctx.touch()
	end
	local toggle: Toggle = strip.FightersToggle
	local function showFighters()
		local on = Selection.fightersOnly
		toggle.State.Text = if on then "ON" else "OFF"
		toggle.Pip.BackgroundColor3 = if on then Theme.Color.Gold else Theme.Color.Secondary
		Theme.setState(toggle, if on then "Active" else "Normal")
	end
	ctx.click(toggle, function()
		Selection.setFightersOnly(not Selection.fightersOnly)
		Fx.pulse(toggle, 0.08)
	end)
	ctx.tip(toggle, function()
		return Descriptions.Commands.FightersOnly
	end)
	local oldTab = toggle:FindFirstChild("Key") -- older bakes carry the dropped V tab
	if oldTab then
		oldTab:Destroy()
	end
	Selection.FightersChanged:Connect(showFighters)
	showFighters()
	Selection.GroupsChanged:Connect(refresh)
	refresh()
	return refresh
end

return Groups
