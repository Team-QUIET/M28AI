if not rawget(_G, 'ClassSimple') then
    -- @intent Policy P2-A6: defines ClassSimple as a thin wrapper delegating to Class(specs) only when missing from _G for LOUD/QUIET compatibility.
    function ClassSimple(specs)
        return Class(specs)
    end
end