--!strict
-- The toast stack under the top bar (Hud.Toast, baked by tools/studio/bake_hud.luau): up to three rows (Row1..Row3),
-- newest at the bottom, older ones dimmer. A toast slides and fades in, lives LIFE s, then fades out; the same text
-- again within MERGE s only renews its row. An older bake without the rows falls back to the single Label.

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local C = Theme.Color
local COLORS: { [string]: Color3 } = { bad = C.Bad, info = C.Body, alert = Color3.fromRGB(255, 170, 60) }
local ROWS, LIFE, MERGE, FADE_OUT, SLIDE = 3, 3, 1, 0.25, 12
local IN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local OUT = TweenInfo.new(FADE_OUT, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local DIM = { [0] = 0, [1] = 0.3, [2] = 0.5 } -- text transparency by age: newest, older, oldest

type Entry = { text: string, color: Color3, seen: number, expires: number, dying: boolean }

local ToastStack = {}

local function look(alpha: number): { [string]: any }
	return { TextTransparency = alpha, TextStrokeTransparency = 0.35 + 0.65 * alpha }
end

-- Returns push(text, kind): kind "bad" (red), "alert" (amber) or "info" (default, body text).
function ToastStack.start(frame: GuiObject): (string, string?) -> ()
	local rows: { TextLabel } = {}
	for i = 1, ROWS do
		local row = frame:FindFirstChild("Row" .. i)
		if not (row and row:IsA("TextLabel")) then
			rows = {}
			break
		end
		rows[i] = row
	end

	if #rows == 0 then -- older bake: one Label, a new toast replaces the last
		local label = frame:FindFirstChild("Label") :: TextLabel
		local token = 0
		return function(text: string, kind: string?)
			token += 1
			local mine = token
			label.Text, label.TextColor3 = text, COLORS[kind or "info"] or C.Body
			frame.Visible = true
			task.delay(LIFE, function()
				if mine == token then
					frame.Visible = false
				end
			end)
		end
	end

	local entries: { Entry } = {}
	local playing: { { Tween } } = {}
	for i in rows do
		playing[i] = {}
	end

	local function play(i: number, target: Instance, info: TweenInfo, goal: { [string]: any })
		local tween = TweenService:Create(target, info, goal)
		table.insert(playing[i], tween)
		tween:Play()
	end

	local function render(fresh: boolean)
		local n = #entries
		frame.Visible = n > 0
		for i, row in rows do
			for _, tween in playing[i] do
				tween:Cancel()
			end
			table.clear(playing[i])
			local e = entries[i]
			row.Visible = e ~= nil
			if not e then
				continue
			end
			row.Text, row.TextColor3 = e.text, e.color
			local slide = row:FindFirstChildWhichIsA("UIPadding")
			local alpha = if e.dying then 1 else DIM[n - i] or 0.5
			if fresh and i == n then -- the newest slides down into place and fades in
				for k, v in look(1) do
					(row :: any)[k] = v
				end
				play(i, row, IN, look(alpha))
				if slide then
					slide.PaddingBottom = UDim.new(0, SLIDE)
					play(i, slide, IN, { PaddingBottom = UDim.new(0, 0) })
				end
			else
				for k, v in look(alpha) do
					(row :: any)[k] = v
				end
				if slide then
					slide.PaddingBottom = UDim.new(0, 0)
				end
			end
		end
	end

	local function expire(e: Entry)
		local i = table.find(entries, e)
		if not i or e.dying then
			return
		end
		local left = e.expires - os.clock()
		if left > 0 then -- renewed by a merge
			task.delay(left, expire, e)
			return
		end
		e.dying = true
		play(i, rows[i], OUT, look(1))
		task.delay(FADE_OUT, function()
			local j = table.find(entries, e)
			if j then
				table.remove(entries, j)
				render(false)
			end
		end)
	end

	return function(text: string, kind: string?)
		local now = os.clock()
		for _, e in entries do
			if e.text == text and not e.dying and now - e.seen < MERGE then
				e.seen, e.expires = now, now + LIFE
				return
			end
		end
		local e: Entry = { text = text, color = COLORS[kind or "info"] or C.Body, seen = now, expires = now + LIFE, dying = false }
		table.insert(entries, e)
		if #entries > ROWS then
			table.remove(entries, 1)
		end
		render(true)
		task.delay(LIFE, expire, e)
	end
end

return ToastStack
