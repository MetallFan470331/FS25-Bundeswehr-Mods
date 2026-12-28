-- LeopardTracks: laesst die Kettenglieder sichtbar mitlaufen.
-- Jede Seite besitzt mehrere Bilder der Kette, die um einen Bruchteil der Gliedteilung versetzt sind.
-- Je nach zurueckgelegtem Weg der jeweiligen Seite wird das passende Bild eingeblendet.

LeopardTracks = {}
LeopardTracks.SPEC_NAME = "spec_" .. g_currentModName .. ".leopardTracks"

function LeopardTracks.prerequisitesPresent(specializations)
    return true
end

function LeopardTracks.initSpecialization()
    local schema = Vehicle.xmlSchema
    schema:setXMLSpecializationType("LeopardTracks")
    schema:register(XMLValueType.FLOAT, "vehicle.leopardTracks#pitch", "Teilung eines Kettenglieds in Metern", 0.19)
    schema:register(XMLValueType.NODE_INDEX, "vehicle.leopardTracks.track(?)#node", "Knoten, dessen Kinder die Kettenbilder sind")
    schema:setXMLSpecializationType()
end

function LeopardTracks.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", LeopardTracks)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdate", LeopardTracks)
end

function LeopardTracks:onLoad(savegame)
    local spec = self[LeopardTracks.SPEC_NAME]
    spec.pitch = self.xmlFile:getValue("vehicle.leopardTracks#pitch", 0.19)
    spec.tracks = {}

    local i = 0
    while true do
        local key = string.format("vehicle.leopardTracks.track(%d)", i)
        if not self.xmlFile:hasProperty(key) then
            break
        end

        local node = self.xmlFile:getValue(key .. "#node", nil, self.components, self.i3dMappings)
        if node ~= nil and getNumOfChildren(node) > 0 then
            local track = { node = node, frames = {}, current = 1, offset = 0 }
            for c = 0, getNumOfChildren(node) - 1 do
                local frame = getChildAt(node, c)
                setVisibility(frame, c == 0)
                table.insert(track.frames, frame)
            end
            table.insert(spec.tracks, track)
        end
        i = i + 1
    end

    if not self.isClient or #spec.tracks == 0 then
        SpecializationUtil.removeEventListener(self, "onUpdate", LeopardTracks)
    end
end

function LeopardTracks:onUpdate(dt)
    local spec = self[LeopardTracks.SPEC_NAME]

    for _, track in ipairs(spec.tracks) do
        local x, y, z = getWorldTranslation(track.node)

        if track.x ~= nil then
            local dirX, dirY, dirZ = localDirectionToWorld(track.node, 0, 0, 1)
            local moved = (x - track.x) * dirX + (y - track.y) * dirY + (z - track.z) * dirZ

            -- grosse Spruenge (Zuruecksetzen des Fahrzeugs) ignorieren
            if math.abs(moved) < 5 then
                track.offset = (track.offset + moved) % spec.pitch
                local count = #track.frames
                local index = math.min(math.floor(track.offset / spec.pitch * count) + 1, count)
                if index ~= track.current then
                    setVisibility(track.frames[track.current], false)
                    setVisibility(track.frames[index], true)
                    track.current = index
                end
            end
        end

        track.x, track.y, track.z = x, y, z
    end
end
