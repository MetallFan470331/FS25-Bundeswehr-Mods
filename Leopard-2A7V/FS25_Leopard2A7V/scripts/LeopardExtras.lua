-- LeopardExtras: Licht, Blinker, Rueckfahrlicht und Lenkgeschwindigkeit.
-- Die Lampen werden hier selbst geschaltet, damit sie sicher an- und wieder ausgehen
-- und die Blinker auch einzeln blinken.

LeopardExtras = {}
LeopardExtras.SPEC_NAME = "spec_" .. g_currentModName .. ".leopardExtras"
LeopardExtras.BLINK_TIME = 760

function LeopardExtras.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Lights, specializations)
end

function LeopardExtras.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("LeopardExtras")
    schema:register(XMLValueType.FLOAT, "vehicle.leopardExtras#steeringDuration", "Sekunden bis zum vollen Lenkeinschlag", 0.6)
    schema:register(XMLValueType.NODE_INDEX, "vehicle.leopardExtras.light(?)#node", "Lampe")
    schema:register(XMLValueType.STRING, "vehicle.leopardExtras.light(?)#type", "main, low, high, brake, reverse, left, right")
    schema:setXMLSpecializationType()
end

function LeopardExtras.registerEventListeners(vehicleType)
    for _, name in ipairs({ "onLoad", "onPostLoad", "onUpdate", "onRegisterActionEvents", "onLightsTypesMaskChanged", "onTurnLightStateChanged" }) do
        SpecializationUtil.registerEventListener(vehicleType, name, LeopardExtras)
    end
end

function LeopardExtras:onLoad(savegame)
    local spec = self[LeopardExtras.SPEC_NAME]
    spec.actionEvents = {}
    spec.lights = {}
    spec.steeringDuration = self.xmlFile:getValue("vehicle.leopardExtras#steeringDuration", 0.6)

    local i = 0
    while true do
        local key = string.format("vehicle.leopardExtras.light(%d)", i)
        if not self.xmlFile:hasProperty(key) then
            break
        end
        local node = self.xmlFile:getValue(key .. "#node", nil, self.components, self.i3dMappings)
        if node ~= nil then
            setVisibility(node, false)
            table.insert(spec.lights, { node = node, type = self.xmlFile:getValue(key .. "#type", "main"), isOn = false })
        end
        i = i + 1
    end
end

function LeopardExtras:onPostLoad(savegame)
    self.wheelSteeringDuration = self[LeopardExtras.SPEC_NAME].steeringDuration
end

function LeopardExtras.getLightStates(lights, time)
    local mask = lights.lightsTypesMask or 0
    local main = bit32.band(mask, 1) ~= 0
    local high = bit32.band(mask, 8) ~= 0
    local blink = time % LeopardExtras.BLINK_TIME < LeopardExtras.BLINK_TIME * 0.5
    local turn = lights.turnLightState
    local hazard = turn == Lights.TURNLIGHT_HAZARD

    return {
        main = main or high,
        low = main and not high,
        high = high,
        brake = lights.brakeLightsVisibility == true,
        reverse = lights.reverseLightsVisibility == true,
        left = blink and (hazard or turn == Lights.TURNLIGHT_LEFT),
        right = blink and (hazard or turn == Lights.TURNLIGHT_RIGHT)
    }
end

function LeopardExtras.updateLights(self)
    local spec = self[LeopardExtras.SPEC_NAME]
    local lights = self.spec_lights
    if not self.isClient or spec.lights == nil or lights == nil then
        return
    end

    local states = LeopardExtras.getLightStates(lights, g_time)
    for _, light in ipairs(spec.lights) do
        local isOn = states[light.type] == true
        if isOn ~= light.isOn then
            light.isOn = isOn
            setVisibility(light.node, isOn)
        end
    end

    if lights.turnLightState ~= nil and lights.turnLightState ~= Lights.TURNLIGHT_OFF then
        self:raiseActive()
    end
end

function LeopardExtras:onUpdate(dt)
    LeopardExtras.updateLights(self)
end

function LeopardExtras:onLightsTypesMaskChanged()
    LeopardExtras.updateLights(self)
end

function LeopardExtras:onTurnLightStateChanged()
    LeopardExtras.updateLights(self)
end

function LeopardExtras:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end
    local spec = self[LeopardExtras.SPEC_NAME]
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection then
        for _, action in ipairs({ InputAction.LEOPARD_BLINK_LEFT, InputAction.LEOPARD_BLINK_RIGHT, InputAction.LEOPARD_BLINK_HAZARD }) do
            local _, eventId = self:addActionEvent(spec.actionEvents, action, self, LeopardExtras.actionEventBlink, false, true, false, true, nil)
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
        end
    end
end

function LeopardExtras.actionEventBlink(self, actionName, inputValue, callbackState, isAnalog)
    local wanted = Lights.TURNLIGHT_HAZARD
    if actionName == InputAction.LEOPARD_BLINK_LEFT then
        wanted = Lights.TURNLIGHT_LEFT
    elseif actionName == InputAction.LEOPARD_BLINK_RIGHT then
        wanted = Lights.TURNLIGHT_RIGHT
    end
    if self.spec_lights.turnLightState == wanted then
        wanted = Lights.TURNLIGHT_OFF
    end
    self:setTurnLightState(wanted)
end
