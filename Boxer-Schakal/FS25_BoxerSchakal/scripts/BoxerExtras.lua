-- BoxerExtras: Licht, Blinker, Rueckfahrlicht und Lenkgeschwindigkeit.
-- Die Lampen werden hier selbst geschaltet, damit sie sicher an- und wieder ausgehen
-- und die Blinker auch einzeln blinken.

BoxerExtras = {}
BoxerExtras.SPEC_NAME = "spec_" .. g_currentModName .. ".boxerExtras"
BoxerExtras.BLINK_TIME = 760

function BoxerExtras.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Lights, specializations)
end

function BoxerExtras.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("BoxerExtras")
    schema:register(XMLValueType.FLOAT, "vehicle.boxerExtras#steeringDuration", "Sekunden bis zum vollen Lenkeinschlag", 0.6)
    schema:register(XMLValueType.NODE_INDEX, "vehicle.boxerExtras.light(?)#node", "Lampe")
    schema:register(XMLValueType.STRING, "vehicle.boxerExtras.light(?)#type", "main, low, high, brake, reverse, left, right")
    schema:setXMLSpecializationType()
end

function BoxerExtras.registerEventListeners(vehicleType)
    for _, name in ipairs({ "onLoad", "onPostLoad", "onUpdate", "onRegisterActionEvents", "onLightsTypesMaskChanged", "onTurnLightStateChanged" }) do
        SpecializationUtil.registerEventListener(vehicleType, name, BoxerExtras)
    end
end

function BoxerExtras:onLoad(savegame)
    local spec = self[BoxerExtras.SPEC_NAME]
    spec.actionEvents = {}
    spec.lights = {}
    spec.steeringDuration = self.xmlFile:getValue("vehicle.boxerExtras#steeringDuration", 0.6)

    local i = 0
    while true do
        local key = string.format("vehicle.boxerExtras.light(%d)", i)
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

function BoxerExtras:onPostLoad(savegame)
    self.wheelSteeringDuration = self[BoxerExtras.SPEC_NAME].steeringDuration
end

function BoxerExtras.getLightStates(lights, time)
    local mask = lights.lightsTypesMask or 0
    local main = bit32.band(mask, 1) ~= 0
    local high = bit32.band(mask, 8) ~= 0
    local blink = time % BoxerExtras.BLINK_TIME < BoxerExtras.BLINK_TIME * 0.5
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

function BoxerExtras.updateLights(self)
    local spec = self[BoxerExtras.SPEC_NAME]
    local lights = self.spec_lights
    if not self.isClient or spec.lights == nil or lights == nil then
        return
    end

    local states = BoxerExtras.getLightStates(lights, g_time)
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

function BoxerExtras:onUpdate(dt)
    BoxerExtras.updateLights(self)
end

function BoxerExtras:onLightsTypesMaskChanged()
    BoxerExtras.updateLights(self)
end

function BoxerExtras:onTurnLightStateChanged()
    BoxerExtras.updateLights(self)
end

function BoxerExtras:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end
    local spec = self[BoxerExtras.SPEC_NAME]
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection then
        for _, action in ipairs({ InputAction.BOXER_BLINK_LEFT, InputAction.BOXER_BLINK_RIGHT, InputAction.BOXER_BLINK_HAZARD }) do
            local _, eventId = self:addActionEvent(spec.actionEvents, action, self, BoxerExtras.actionEventBlink, false, true, false, true, nil)
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
        end
    end
end

function BoxerExtras.actionEventBlink(self, actionName, inputValue, callbackState, isAnalog)
    local wanted = Lights.TURNLIGHT_HAZARD
    if actionName == InputAction.BOXER_BLINK_LEFT then
        wanted = Lights.TURNLIGHT_LEFT
    elseif actionName == InputAction.BOXER_BLINK_RIGHT then
        wanted = Lights.TURNLIGHT_RIGHT
    end
    if self.spec_lights.turnLightState == wanted then
        wanted = Lights.TURNLIGHT_OFF
    end
    self:setTurnLightState(wanted)
end
