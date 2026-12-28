-- PumaExtras: Licht, Blinker, Rueckfahrlicht und Lenkgeschwindigkeit.
-- Die Lampen werden hier selbst geschaltet, damit sie sicher an- und wieder ausgehen
-- und die Blinker auch einzeln blinken.

PumaExtras = {}
PumaExtras.SPEC_NAME = "spec_" .. g_currentModName .. ".pumaExtras"
PumaExtras.BLINK_TIME = 760

function PumaExtras.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Lights, specializations)
end

function PumaExtras.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("PumaExtras")
    schema:register(XMLValueType.FLOAT, "vehicle.pumaExtras#steeringDuration", "Sekunden bis zum vollen Lenkeinschlag", 0.6)
    schema:register(XMLValueType.NODE_INDEX, "vehicle.pumaExtras.light(?)#node", "Lampe")
    schema:register(XMLValueType.STRING, "vehicle.pumaExtras.light(?)#type", "main, low, high, brake, reverse, left, right")
    schema:setXMLSpecializationType()
end

function PumaExtras.registerEventListeners(vehicleType)
    for _, name in ipairs({ "onLoad", "onPostLoad", "onUpdate", "onRegisterActionEvents", "onLightsTypesMaskChanged", "onTurnLightStateChanged" }) do
        SpecializationUtil.registerEventListener(vehicleType, name, PumaExtras)
    end
end

function PumaExtras:onLoad(savegame)
    local spec = self[PumaExtras.SPEC_NAME]
    spec.actionEvents = {}
    spec.lights = {}
    spec.steeringDuration = self.xmlFile:getValue("vehicle.pumaExtras#steeringDuration", 0.6)

    local i = 0
    while true do
        local key = string.format("vehicle.pumaExtras.light(%d)", i)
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

function PumaExtras:onPostLoad(savegame)
    self.wheelSteeringDuration = self[PumaExtras.SPEC_NAME].steeringDuration
end

function PumaExtras.getLightStates(lights, time)
    local mask = lights.lightsTypesMask or 0
    local main = bit32.band(mask, 1) ~= 0
    local high = bit32.band(mask, 8) ~= 0
    local blink = time % PumaExtras.BLINK_TIME < PumaExtras.BLINK_TIME * 0.5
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

function PumaExtras.updateLights(self)
    local spec = self[PumaExtras.SPEC_NAME]
    local lights = self.spec_lights
    if not self.isClient or spec.lights == nil or lights == nil then
        return
    end

    local states = PumaExtras.getLightStates(lights, g_time)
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

function PumaExtras:onUpdate(dt)
    PumaExtras.updateLights(self)
end

function PumaExtras:onLightsTypesMaskChanged()
    PumaExtras.updateLights(self)
end

function PumaExtras:onTurnLightStateChanged()
    PumaExtras.updateLights(self)
end

function PumaExtras:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if not self.isClient then
        return
    end
    local spec = self[PumaExtras.SPEC_NAME]
    self:clearActionEventsTable(spec.actionEvents)

    if isActiveForInputIgnoreSelection then
        for _, action in ipairs({ InputAction.PUMA_BLINK_LEFT, InputAction.PUMA_BLINK_RIGHT, InputAction.PUMA_BLINK_HAZARD }) do
            local _, eventId = self:addActionEvent(spec.actionEvents, action, self, PumaExtras.actionEventBlink, false, true, false, true, nil)
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
        end
    end
end

function PumaExtras.actionEventBlink(self, actionName, inputValue, callbackState, isAnalog)
    local wanted = Lights.TURNLIGHT_HAZARD
    if actionName == InputAction.PUMA_BLINK_LEFT then
        wanted = Lights.TURNLIGHT_LEFT
    elseif actionName == InputAction.PUMA_BLINK_RIGHT then
        wanted = Lights.TURNLIGHT_RIGHT
    end
    if self.spec_lights.turnLightState == wanted then
        wanted = Lights.TURNLIGHT_OFF
    end
    self:setTurnLightState(wanted)
end
