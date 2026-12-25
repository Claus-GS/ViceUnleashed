-- The mod draws its notes itself: each new one is put into fake.notes as well, where vh.notify's go. And what the
-- plugin goes by is checked on every frame of every test: the mod knows whether it drew anything.
if fake.notesWatched then return end
fake.notesWatched = true
local frame, last = fake.frame, nil
function fake.frame(n)
  for _ = 1, n or 1 do
    frame(1)
    local st = fake.mod_vh and fake.mod_vh.exports.state and fake.mod_vh.exports.state()
    local key = st and st.note and st.noteAt .. st.note
    if key and key ~= last then fake.notes[#fake.notes + 1] = st.note end
    last = key
    if st and not fake.mod_vh.failed and not st.stopped then
      assert(st.drew == (#fake.draws > 0), "the mod says it drew: " .. tostring(st.drew) .. ", and " .. #fake.draws ..
        " things are on the screen")
    end
  end
end
