-- LeopardReset: faehrt Turm und Rohr auf Tastendruck in die Ausgangsposition (exakt 0 Grad).
-- Die Bewegung rechnet der Server, im Mehrspieler schickt der Client nur die Anforderung.

LeopardReset = {}
LeopardReset.SPEC_NAME = "spec_" .. g_currentModName .. ".leopardReset"

LeopardResetEvent = {}
local LeopardResetEvent_mt = Class(LeopardResetEvent, Event)
InitEventClass(LeopardResetEvent, "LeopardResetEvent")

function LeopardResetEvent.emptyNew()
    return Event.new(LeopardResetEvent_mt)
end

function LeopardResetEvent.new(vehicle)
    local self = LeopardResetEvent.emptyNew()
    self.vehicle = vehicle
    return self
end

function LeopardResetEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self:run(connection)
end

function LeopardResetEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
end

function LeopardResetEvent:run(connection)
    if self.vehicle ~= nil and self.vehicle.startLeopardReset ~= nil then
        self.vehicle:startLeopardReset()
    end
end

function LeopardReset.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Cylindered, specializations)
end

function LeopardReset.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("LeopardReset")
    schema:register(XMLValueType.NODE_INDEX, "vehicle.leopardReset.tool(?)#node", "Knoten des movingTools")
    schema:register(XMLValueType.ANGLE, "vehicle.leopardReset.tool(?)#speed", "Geschwindigkeit in Grad pro Sekunde", 20)
    schema:register(XMLValueType.ANGLE, "vehicle.leopardReset.tool(?)#acceleration", "Beschleunigung in Grad pro Quadratsekunde", 40)
    schema:setXMLSpecializationType()
end

function LeopardReset.registerFunctions(vehicleType)
    SpecializationUtil.registerFunction(vehicleType, "startLeopardReset", LeopardReset.startLeopardReset)
end

function LeopardReset.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", LeopardReset)
    SpecializationUtil.registerEventListener(vehicleType, "onLoadFinished", LeopardReset)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdate", LeopardReset)
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", LeopardReset)
end

function LeopardReset:onLoad(savegame)
    local spec = self[LeopardReset.SPEC_NAME]
    spec.actionEvents = {}
    spec.tools = {}

    local i = 0
    while true do
        local key = string.format("vehicle.leopardReset.tool(%d)", i)
        if not self.xmlFile:hasProperty(key) then
            break
        end
        local node = self.xmlFile:getValue(key .. "#node", nil, self.components, self.i3dMappings)
        if node ~= nil then
            table.insert(spec.tools, {
                node = node,
                maxSpeed = self.xmlFile:getValue(key .. "#speed", 20),
                acceleration = self.xmlFile:getValue(key .. "#acceleration", 40),
                speed = 0,
                active = false
            })
        end
        i = i + 1
    end
end

function LeopardReset:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end

    local spec = self[LeopardReset.SPEC_NAME]
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection then
        local _, eventId = self:addActionEvent(spec.actionEvents, InputAction.LEOPARD_RESET, self, LeopardReset.actionEventReset, false, true, false, true, nil)
        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
    end
end

function LeopardReset.actionEventReset(self, actionName, inputValue, callbackState, isAnalog)
    if self.isServer then
        self:startLeopardReset()
    else
        g_client:getServerConnection():sendEvent(LeopardResetEvent.new(self))
    end
end

function LeopardReset:startLeopardReset()
    if not self.isServer then
        return
    end
    for _, tool in ipairs(self[LeopardReset.SPEC_NAME].tools) do
        tool.active = true
        tool.speed = 0
    end
    self:raiseActive()
end

-- naechster Winkel auf dem Weg nach 0, mit Anfahren und Abbremsen
function LeopardReset.getNextAngle(tool, angle, dt)
    local seconds = dt * 0.001
    angle = angle - 2 * math.pi * math.floor((angle + math.pi) / (2 * math.pi))

    local remaining = math.abs(angle)
    local brakeSpeed = math.sqrt(2 * tool.acceleration * remaining)
    tool.speed = math.min(tool.speed + tool.acceleration * seconds, tool.maxSpeed, brakeSpeed)

    local step = math.max(tool.speed * seconds, 0.00005)
    if remaining <= step then
        tool.speed = 0
        return 0, true
    end
    if angle > 0 then
        return angle - step, false
    end
    return angle + step, false
end

function LeopardReset:onUpdate(dt)
    if not self.isServer then
        return
    end

    local cylindered = self.spec_cylindered
    local moving = false

    for _, tool in ipairs(self[LeopardReset.SPEC_NAME].tools) do
        if tool.active then
            local movingTool = cylindered.nodesToMovingTools[tool.node]

            if movingTool == nil or (movingTool.move ~= nil and math.abs(movingTool.move) > 0.001) then
                -- der Spieler steuert selbst: Rueckstellung dieses Teils abbrechen
                tool.active = false
            else
                local axis = movingTool.rotationAxis
                local angle, finished = LeopardReset.getNextAngle(tool, movingTool.curRot[axis], dt)

                movingTool.curRot[axis] = angle
                movingTool.lastRotSpeed = 0
                setRotation(movingTool.node, movingTool.curRot[1], movingTool.curRot[2], movingTool.curRot[3])

                if movingTool.playSound then
                    cylindered.movingToolNeedsSound = true
                end
                if self.setMovingToolDirty ~= nil then
                    self:setMovingToolDirty(movingTool.node)
                end
                movingTool.networkPositionIsDirty = true
                if movingTool.dirtyFlag ~= nil then
                    self:raiseDirtyFlags(movingTool.dirtyFlag)
                end

                tool.active = not finished
                moving = moving or tool.active
            end
        end
    end

    if moving then
        self:raiseActive()
    end
end

-- schreibt eine Kontrollzeile ins log.txt: Ist der feste Koerper vorhanden?
function LeopardReset:onLoadFinished(savegame)
    local node = self.components[1].node
    local _, y, _ = getWorldTranslation(node)
    print(string.format("  leopard2A7V: Physik-Typ %s (Dynamisch = %s), Masse %.1f t, Hoehe %.2f", tostring(getRigidBodyType(node)), tostring(RigidBodyType.DYNAMIC), getMass(node), y))
end
