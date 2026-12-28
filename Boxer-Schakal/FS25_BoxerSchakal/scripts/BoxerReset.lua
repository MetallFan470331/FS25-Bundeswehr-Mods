-- BoxerReset: faehrt Turm und Rohr auf Tastendruck in die Ausgangsposition (exakt 0 Grad).
-- Die Bewegung rechnet der Server, im Mehrspieler schickt der Client nur die Anforderung.

BoxerReset = {}
BoxerReset.SPEC_NAME = "spec_" .. g_currentModName .. ".boxerReset"

BoxerResetEvent = {}
local BoxerResetEvent_mt = Class(BoxerResetEvent, Event)
InitEventClass(BoxerResetEvent, "BoxerResetEvent")

function BoxerResetEvent.emptyNew()
    return Event.new(BoxerResetEvent_mt)
end

function BoxerResetEvent.new(vehicle)
    local self = BoxerResetEvent.emptyNew()
    self.vehicle = vehicle
    return self
end

function BoxerResetEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self:run(connection)
end

function BoxerResetEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
end

function BoxerResetEvent:run(connection)
    if self.vehicle ~= nil and self.vehicle.startBoxerReset ~= nil then
        self.vehicle:startBoxerReset()
    end
end

function BoxerReset.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Cylindered, specializations)
end

function BoxerReset.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("BoxerReset")
    schema:register(XMLValueType.NODE_INDEX, "vehicle.boxerReset.tool(?)#node", "Knoten des movingTools")
    schema:register(XMLValueType.ANGLE, "vehicle.boxerReset.tool(?)#speed", "Geschwindigkeit in Grad pro Sekunde", 20)
    schema:register(XMLValueType.ANGLE, "vehicle.boxerReset.tool(?)#acceleration", "Beschleunigung in Grad pro Quadratsekunde", 40)
    schema:setXMLSpecializationType()
end

function BoxerReset.registerFunctions(vehicleType)
    SpecializationUtil.registerFunction(vehicleType, "startBoxerReset", BoxerReset.startBoxerReset)
end

function BoxerReset.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", BoxerReset)
    SpecializationUtil.registerEventListener(vehicleType, "onLoadFinished", BoxerReset)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdate", BoxerReset)
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", BoxerReset)
end

function BoxerReset:onLoad(savegame)
    local spec = self[BoxerReset.SPEC_NAME]
    spec.actionEvents = {}
    spec.tools = {}

    local i = 0
    while true do
        local key = string.format("vehicle.boxerReset.tool(%d)", i)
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

function BoxerReset:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end

    local spec = self[BoxerReset.SPEC_NAME]
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection then
        local _, eventId = self:addActionEvent(spec.actionEvents, InputAction.BOXER_RESET, self, BoxerReset.actionEventReset, false, true, false, true, nil)
        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
    end
end

function BoxerReset.actionEventReset(self, actionName, inputValue, callbackState, isAnalog)
    if self.isServer then
        self:startBoxerReset()
    else
        g_client:getServerConnection():sendEvent(BoxerResetEvent.new(self))
    end
end

function BoxerReset:startBoxerReset()
    if not self.isServer then
        return
    end
    for _, tool in ipairs(self[BoxerReset.SPEC_NAME].tools) do
        tool.active = true
        tool.speed = 0
    end
    self:raiseActive()
end

-- naechster Winkel auf dem Weg nach 0, mit Anfahren und Abbremsen
function BoxerReset.getNextAngle(tool, angle, dt)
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

function BoxerReset:onUpdate(dt)
    if not self.isServer then
        return
    end

    local cylindered = self.spec_cylindered
    local moving = false

    for _, tool in ipairs(self[BoxerReset.SPEC_NAME].tools) do
        if tool.active then
            local movingTool = cylindered.nodesToMovingTools[tool.node]

            if movingTool == nil or (movingTool.move ~= nil and math.abs(movingTool.move) > 0.001) then
                -- der Spieler steuert selbst: Rueckstellung dieses Teils abbrechen
                tool.active = false
            else
                local axis = movingTool.rotationAxis
                local angle, finished = BoxerReset.getNextAngle(tool, movingTool.curRot[axis], dt)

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
function BoxerReset:onLoadFinished(savegame)
    local node = self.components[1].node
    local _, y, _ = getWorldTranslation(node)
    print(string.format("  boxerSchakal: Physik-Typ %s (Dynamisch = %s), Masse %.1f t, Hoehe %.2f", tostring(getRigidBodyType(node)), tostring(RigidBodyType.DYNAMIC), getMass(node), y))
end
