-- tiny copy of the server loop: real Core at 10 Hz, deep copies, same event order as Main
return function(H, Ctx, Core, Layout)
  local S = { s = Core.newState(), rt = Core.newRuntime(), acc = 0, lite = 0, full = 0, on = true, tick = true, log = {} }
  local function copy(t) if type(t) ~= "table" then return t end local o = {}; for k, v in t do o[k] = copy(v) end return o end
  function S.sendLite() local s, rt, f = S.s, S.rt, S.rt.fight
    local l = copy({ cur = s.cur, piece = s.piece, maxPiece = s.maxPiece, gauge = s.gauge, den = s.den, potions = s.potions, session = s.session, rates = {}, field = S.pos.room and rt.fields[S.pos.room] or nil,
      fight = f and { room = f.room, boss = f.boss, hp = f.hp, max = f.max, hearts = f.hearts, maxHearts = f.maxHearts, left = f.left, phase = f.phase } or nil })
    Ctx.lite = l; for _, k in { "cur", "piece", "maxPiece", "gauge", "den", "potions" } do Ctx.state[k] = l[k] end; Ctx.fire("lite", l) end
  function S.sendFull() Ctx.state = copy(S.s); Ctx.rt.dirty = true; Ctx.ready = true; Ctx.fire("state", Ctx.state) end
  function S.locate() local p = H.hrp.CFrame.Position; S.pos = Layout.locate(p.X, p.Y - 3, p.Z) end
  function S.step(dt)
    S.acc += dt; S.lite += dt; S.full += dt
    if S.acc >= 0.1 then
      S.locate()
      if S.before then S.before(S.acc) end
      if S.tick then Core.tick(S.s, S.rt, S.acc, S.pos) end
      S.acc = 0
      local ev = copy(S.rt.events); S.rt.events = {}
      for _, e in ev do S.log[e.kind] = (S.log[e.kind] or 0) + 1; if S.ev then S.ev(e) end; Ctx.fire("ev:" .. e.kind, e.data) end
      if S.full >= 0.5 then S.full = 0; S.sendFull() end
    end
    if S.lite >= 0.2 then S.lite = 0; S.sendLite() end
  end
  S.locate()
  return S
end
