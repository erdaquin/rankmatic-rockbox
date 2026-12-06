-- Album ranking for the native Eros Q, Rockbox 4.0.
require("buttons")
require("settings")
require("rbsettings")
local key = rb.buttons
local root = rb.current_path() .. "Rankmatic/"

local db = "/.rockbox/database_"
local index = db .. "idx.tcd"
local preview_path = root .. "audition.m3u8"
local preview_active, preview_allowed = false, false
local magic = string.char(16) .. "HCT"
local function fail(message) error(message, 0) end
local function div(a,b) return (a - a % b) / b end
local function u32(s,p)
    local a,b,c,d = s:byte(p,p+3)
    return a + 256*(b + 256*(c + 256*d))
end
local function readn(f,n)
    local s = f:read(n)
    if not s or #s ~= n then fail("Incomplete database read") end
    return s
end
local function setting(name)
    return rb.settings.read("global_settings", rb.system.global_settings[name], "system")
end
local function openfile(path,mode) return assert(io.open(path,mode)) end
local function master()
    local f = openfile(index,"rb")
    local h = readn(f,24)
    local n = u32(h,9)
    if h:sub(1,4) ~= magic or n < 0 or f:seek("end") ~= 24+96*n or u32(h,21) ~= 0 then
        fail("Unexpected or busy database")
    end
    assert(f:seek("set",24))
    return f,h,n
end
local function tagfile(i)
    local f = openfile(db .. i .. ".tcd","rb")
    local h = readn(f,12)
    assert(h:sub(1,4)==magic and f:seek("end")==12+u32(h,5),"Invalid tag file")
    return f
end
local function tag(f,offset)
    assert(offset>=12 and f:seek("set",offset))
    local len = u32(readn(f,8),1)
    assert(len>0 and len<4096,"Invalid tag length")
    return assert(readn(f,len):match("^([^%z]*)%z"))
end
local function catalog()
    local f,h,n = master()
    local title,artist,band,path = tagfile(1),tagfile(0),tagfile(7),tagfile(4)
    local song_titles = tagfile(3)
    local albums,byname,tracks = {},{},{}
    for i=1,n do
        local r = readn(f,96)
        if u32(r,93)%2 == 0 then
            local name = tag(title,u32(r,5))
            local who = tag(band,u32(r,29))
            if who == "<Untagged>" or who == "" then who = tag(artist,u32(r,1)) end
            local filename = tag(path,u32(r,17))
            local dir = filename:match("^(.*)/") or ""
            if name == "<Untagged>" or name == "" then name = dir:match("([^/]+)$") or "Unknown album" end
            local id = who .. "\0" .. name
            if not byname[id] then
                byname[id] = {name=name,who=who,id=id,songs={}}
                albums[#albums+1] = byname[id]
            end
            local album = byname[id]
            album.songs[#album.songs+1] = {path=filename, length=u32(r,57), title=tag(song_titles,u32(r,13)),
                disc=u32(r,41), number=u32(r,45)}
            local stars = u32(r,65)
            if stars > 0 then
                album.stars = math.max(album.stars or 0, math.min(5,stars))
            end
            tracks[i] = album
        end
        if i%64==0 then rb.yield() end
    end
    for _,fd in ipairs({f,title,artist,band,path,song_titles}) do assert(fd:close()) end
    table.sort(albums,function(a,b) return a.id<b.id end)
    return albums,tracks,h,n
end
local function same_catalog(a,b)
    if #a~=#b then return false end
    for i,v in ipairs(a) do if v.id~=b[i].id then return false end end
    return true
end
local function button()
    while true do
        local b = rb.button_get(true)
        if b==key.BUTTON_PREV or b==key.BUTTON_NEXT or b==key.BUTTON_PLAY or b==key.BUTTON_BACK or b==key.BUTTON_MENU or b==key.BUTTON_SCROLL_FWD or b==key.BUTTON_SCROLL_BACK then return b end
        local repeat_flag=key.BUTTON_REPEAT or 0
        if key.BUTTON_VOL_UP and (b==key.BUTTON_VOL_UP or b==key.BUTTON_VOL_UP+repeat_flag) then
            rb.adjust_volume(1)
        elseif key.BUTTON_VOL_DOWN and (b==key.BUTTON_VOL_DOWN or b==key.BUTTON_VOL_DOWN+repeat_flag) then
            rb.adjust_volume(-1)
        else
            rb.default_event_handler(b)
        end
    end
end
local _,_,line = rb.font_getstringsize("Ag",rb.FONT_UI)
local DRAW_FOREGROUND, DRAW_SOLID = 2, 3

local function comparison_layout(a,b,i,n,playing,side,style)
    local width,height=rb.LCD_WIDTH,rb.LCD_HEIGHT
    local inset=2
    local font,row=rb.FONT_UI,line
    if row*10>height then
        font=rb.FONT_SYSFIXED or 0
        local _,_,small=rb.font_getstringsize("Ag",font)
        row=small
    end
    rb.lcd_setfont(font)
    local function measure(text)
        local _,pixels=rb.font_getstringsize(text,font)
        return pixels
    end
    local function fit(text,space)
        if measure(text)<=space then return text end
        local short=""
        for glyph in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if measure(short..glyph.."...")>space then break end
            short=short..glyph
        end
        return short.."..."
    end
    local function put(text,y,space,right)
        local fitted=fit(text,space)
        rb.lcd_putsxy(right and width-inset-measure(fitted) or inset,y,fitted)
    end
    local content_width=width-2*inset
    local function pair(left,right,y)
        local reserve=math.min(measure(right),content_width-measure(left)-4)
        put(left,y,content_width-math.max(0,reserve)-4)
        if reserve>=measure("...") then put(right,y,reserve,true) end
    end
    local fg,bg=style.foreground,style.background
    if fg==bg then fg,bg=0,65535 end
    rb.lcd_set_drawmode(DRAW_SOLID)
    rb.lcd_set_foreground(fg)
    rb.lcd_set_background(bg)
    local function album(a,control,y,track)
        rb.lcd_fillrect(0,y,width,row)
        rb.lcd_set_foreground(bg)
        rb.lcd_set_background(fg)
        -- Draw glyphs over the filled band without blitting the theme backdrop.
        rb.lcd_set_drawmode(DRAW_FOREGROUND)
        pair(control,track or "",y)
        rb.lcd_set_drawmode(DRAW_SOLID)
        rb.lcd_set_foreground(fg)
        rb.lcd_set_background(bg)
        put(a.name,y+row,content_width)
        put(a.who,y+2*row,content_width,true)
    end
    local function scaled(y) return div(y*height,613) end
    local top=math.max(row,math.min(scaled(104),height-8*row))
    local second=math.max(top+3*row,math.min(scaled(278),height-5*row))
    rb.lcd_clear_display()
    local progress=i.."/"..n
    local prompt="Pick the better album"
    if measure(prompt)+measure(progress)+4>content_width then prompt="Pick an album" end
    put(progress,0,content_width,true)
    put(prompt,0,content_width-measure(progress)-4)
    album(a,"<< RW",top,side==1 and playing or nil)
    album(b,"FF >>",second,side==2 and playing or nil)
    put("WHEEL: audition track",height-2*row,content_width)
    local footer="BACK: Undo  MENU: Save and Exit"
    if measure(footer)>content_width then footer="BACK: Undo  MENU: Save" end
    put(footer,height-row,content_width)
    rb.lcd_update()
    rb.lcd_set_foreground(style.foreground)
    rb.lcd_set_background(style.background)
    rb.lcd_set_drawmode(style.drawmode)
    rb.lcd_setfont(rb.FONT_UI)
end

local function stop_preview()
    if preview_active then
        rb.audio("stop")
        preview_active=false
    end
end

local function audition(album)
    local available={}
    for _,song in ipairs(album.songs) do
        if not song.path:find("[\r\n]") and rb.file_exists(song.path) then
            available[#available+1]=song
        end
    end
    if #available==0 then
        rb.splash(rb.HZ,"No playable tracks found")
        return
    end
    if not preview_allowed and rb.playlist("amount")>0 then
        rb.lcd_clear_display()
        rb.lcd_putsxy(1,0,"Audition replaces the current queue")
        rb.lcd_putsxy(1,line*2,"PLAY: continue   BACK: cancel")
        rb.lcd_update()
        while true do
            local k=button()
            if k==key.BUTTON_BACK or k==key.BUTTON_MENU then return end
            if k==key.BUTTON_PLAY then break end
        end
    end
    preview_allowed=true
    stop_preview()
    local song=available[math.random(#available)]
    local elapsed=math.random(math.max(1,song.length))-1
    local f=openfile(preview_path,"wb")
    assert(f:write(song.path,"\n"))
    assert(f:close())
    rb.audio("stop")
    assert(rb.playlist("create",root:sub(1,-2),"audition.m3u8")==0 and rb.playlist("amount")==1,
        "Could not open audition playlist")
    preview_active=true
    rb.playlist("start",0,elapsed,0)
    if song.title~="<Untagged>" and song.title~="" then return song.title end
    return song.path:match("([^/]+)$") or song.path
end

local function compare(a,b,i,n)
    local playing,side
    local style={
        foreground=rb.lcd_get_foreground(),
        background=rb.lcd_get_background(),
        drawmode=rb.lcd_get_drawmode(),
    }
    local function draw()
        comparison_layout(a,b,i,n,playing,side,style)
    end
    draw()
    local last_direction,last_tick
    while true do
        local k=button()
        if k==key.BUTTON_SCROLL_BACK or k==key.BUTTON_SCROLL_FWD then
            local tick=rb.current_tick()
            if k~=last_direction or tick-last_tick>=div(rb.HZ,2) then
                local next_side=k==key.BUTTON_SCROLL_BACK and 1 or 2
                local track=audition(next_side==1 and a or b)
                if track then playing,side=track,next_side end
                draw()
            end
            last_direction,last_tick=k,rb.current_tick()
        elseif k==key.BUTTON_MENU or k==key.BUTTON_BACK or k==key.BUTTON_PREV or k==key.BUTTON_NEXT then
            stop_preview()
            if k==key.BUTTON_MENU then return nil end
            if k==key.BUTTON_BACK then return "U" end
            return k==key.BUTTON_PREV and "L" or "R"
        end
    end
end
local function append(journal,c)
    local f=openfile(journal,"ab")
    assert(f:write(c))
    assert(f:close())
end

local function read_choices(journal)
    local f=openfile(journal,"rb")
    local data=f:read("*a") or ""
    assert(f:close())
    local targets,seeds,choices={},{},{}
    local at=1
    while data:sub(at,at)~="\n" do
        local start,last,stars,n=data:find("|([1-5]):(%d+):",at)
        if start~=at then
            start,last,n=data:find("(%d+):",at)
            stars=nil
        end
        local length=tonumber(n)
        assert(start==at and length and length>0 and length<=#data-last,"Invalid saved choices header")
        local entry={id=data:sub(last+1,last+length),stars=tonumber(stars)}
        local list=stars and seeds or targets
        list[#list+1]=entry
        at=last+length+1
    end
    for c in data:sub(at+1):gmatch(".") do
        if c=="U" then
            choices[#choices]=nil
        else
            assert(c=="L" or c=="R","Invalid saved choices")
            choices[#choices+1]=c
        end
    end
    return targets,seeds,choices,data
end

local function archive_choices(journal,data)
    local folder=root.."choices-old"
    -- Rockbox 4.0 Lua does not expose mkdir. Keep backups beside the
    -- active journal until the archive directory exists.
    local prefix=rb.dir_exists(folder) and (folder.."/") or (folder.."-")
    local stem=prefix..journal:match("([^/]+)$").."-"..os.date("%Y-%m-%d")
    local dest=stem
    local serial=1
    while rb.file_exists(dest) do
        serial=serial+1
        dest=stem.."-"..serial
    end
    if data then
        local f=openfile(dest..".tmp","wb")
        assert(f:write(data))
        assert(f:close())
        assert(os.rename(dest..".tmp",dest))
    else
        assert(os.rename(journal,dest))
    end
end

local function save_choices(journal,targets,seeds,choices,previous)
    local f=openfile(journal..".tmp","wb")
    for _,a in ipairs(targets) do assert(f:write(#a.id..":"..a.id)) end
    for _,a in ipairs(seeds) do assert(f:write("|"..a.stars..":"..#a.id..":"..a.id)) end
    assert(f:write("\n",table.concat(choices)))
    assert(f:close())
    if previous then archive_choices(journal,previous) end
    assert(os.rename(journal..".tmp",journal))
end

-- Recover completed insertions and the bounds of the unfinished insertion.
local function saved_positions(targets,seeds,choices)
    local ordered={}
    for i,a in ipairs(seeds) do ordered[i]=a end
    local vote,partial,lower,upper=1
    for _,a in ipairs(targets) do
        local lo,hi=0,#ordered
        while lo<hi and choices[vote] do
            local mid=div(lo+hi,2)
            if choices[vote]=="L" then hi=mid else lo=mid+1 end
            vote=vote+1
        end
        if lo<hi then
            partial,lower,upper=a.id,lo,hi
            break
        end
        table.insert(ordered,lo+1,a)
    end
    assert(vote>#choices,"Excess saved choices")
    local position={}
    for i,a in ipairs(ordered) do position[a.id]=i end
    return position,partial,lower,upper
end

local function reconcile(journal,targets,seeds)
    if not rb.file_exists(journal) then return targets,{} end
    local old,old_seeds,choices,data=read_choices(journal)
    local known={}
    for _,a in ipairs(targets) do known[a.id]=a end
    local pending={}
    for _,a in ipairs(old) do
        if known[a.id] then
            pending[#pending+1]=known[a.id]
            known[a.id]=nil
        end
    end
    for _,a in ipairs(targets) do
        if known[a.id] then pending[#pending+1]=a end
    end
    local same=same_catalog(old,pending) and same_catalog(old_seeds,seeds)
    if same then
        for i,a in ipairs(seeds) do
            if a.stars~=old_seeds[i].stars then same=false break end
        end
    end
    if same then return pending,choices end
    if #pending==0 then
        archive_choices(journal)
        return pending,{}
    end
    local pos,partial,lower,upper=saved_positions(old,old_seeds,choices)
    local ordered,migrated={},{}
    for i,a in ipairs(seeds) do ordered[i]=a end
    for _,a in ipairs(pending) do
        local lo,hi=0,#ordered
        while lo<hi do
            local mid=div(lo+hi,2)
            local pivot=pos[ordered[mid+1].id]
            local candidate=pos[a.id]
            local c
            if pivot and candidate then
                c=candidate<pivot and "L" or "R"
            elseif pivot and a.id==partial then
                if pivot<=lower then c="R" elseif pivot>upper then c="L" end
            end
            if not c then break end
            migrated[#migrated+1]=c
            if c=="L" then hi=mid else lo=mid+1 end
        end
        if lo<hi then break end
        table.insert(ordered,lo+1,a)
    end
    save_choices(journal,pending,seeds,migrated,data)
    return pending,migrated
end

local function replay(targets,seeds,journal)
    local choices
    targets,choices=reconcile(journal,targets,seeds)
    if not rb.file_exists(journal) then save_choices(journal,targets,seeds,choices) end
    while true do
        local ordered={}
        for i,a in ipairs(seeds) do ordered[i]=a end
        local vote, undo=1,false
        for i,a in ipairs(targets) do
            local lo,hi=0,#ordered
            while lo<hi do
                local mid=div(lo+hi,2)
                local c=choices[vote]
                while not c do
                    c=compare(a,ordered[mid+1],i,#targets)
                    if not c then return end
                    if c=="U" and #choices==0 then
                        rb.splash(rb.HZ,"No comparison to undo")
                        c=nil
                    elseif c=="U" then
                        append(journal,c)
                        choices[#choices]=nil
                        undo=true
                    else
                        append(journal,c)
                        choices[#choices+1]=c
                    end
                end
                if undo then break end
                if c=="L" then hi=mid else lo=mid+1 end
                vote=vote+1
            end
            if undo then break end
            table.insert(ordered,lo+1,a)
        end
        if not undo then
            assert(vote>#choices,"Excess saved choices")
            rb.lcd_clear_display()
            rb.lcd_putsxy(1,0,"Ranking complete")
            rb.lcd_putsxy(1,line*2,"PLAY: apply track ratings")
            rb.lcd_putsxy(1,line*3,"BACK: undo   MENU: save and exit")
            rb.lcd_update()
            while true do
                local k=button()
                if k==key.BUTTON_MENU then return end
                if k==key.BUTTON_PLAY then return ordered end
                if k==key.BUTTON_BACK and #choices>0 then
                    append(journal,"U")
                    choices[#choices]=nil
                    break
                elseif k==key.BUTTON_BACK then
                    return
                end
            end
        end
    end
end

local function menu(title,items)
    local selected=1
    local rows=math.max(1,div(rb.LCD_HEIGHT,line)-2)
    while true do
        rb.lcd_clear_display()
        rb.lcd_putsxy(1,0,title)
        local first=math.max(1,selected-rows+1)
        for i=first,math.min(#items,first+rows-1) do
            rb.lcd_putsxy(1,(i-first+1)*line,(i==selected and "> " or "  ")..items[i])
        end
        rb.lcd_update()
        local k=button()
        if k==key.BUTTON_BACK or k==key.BUTTON_MENU then return end
        if k==key.BUTTON_PLAY then return selected end
        if k==key.BUTTON_PREV or k==key.BUTTON_SCROLL_BACK then selected=(selected+#items-2)%#items+1 end
        if k==key.BUTTON_NEXT or k==key.BUTTON_SCROLL_FWD then selected=selected%#items+1 end
    end
end

local function ratings(ordered,seeds)
    local fixed,result={},{}
    for _,a in ipairs(seeds) do fixed[a.id]=a.stars end
    local n=#ordered
    if #seeds==0 then
        for i,a in ipairs(ordered) do
            result[a.id]=n==1 and 5 or 1+div(8*(n-i)+n-1,2*(n-1))
        end
        return result
    end
    local i,upper=1,5
    while i<=n do
        local j=i
        while j<=n and not fixed[ordered[j].id] do j=j+1 end
        local lower=j<=n and fixed[ordered[j].id] or 1
        local span=j-i+1
        for k=i,j-1 do
            result[ordered[k].id]=lower+div(2*(upper-lower)*(j-k)+span,2*span)
        end
        i,upper=j+1,lower
    end
    return result
end

local order_path=root.."ranking-order"
local function ranked_albums(albums)
    local positions={}
    if rb.file_exists(order_path) then
        local f=openfile(order_path,"rb")
        local data=f:read("*a") or ""
        assert(f:close())
        local offset,position=1,0
        while offset<=#data do
            local start,last,stars,length=data:find("([1-5]),(%d+):",offset)
            if start~=offset then break end
            length=tonumber(length)
            if not length or length<1 or length>#data-last then break end
            local id=data:sub(last+1,last+length)
            position=position+1
            positions[id]={position=position,stars=tonumber(stars)}
            offset=last+length+1
        end
    end
    local ordered={}
    for i,a in ipairs(albums) do ordered[i]=a end
    local function position(a)
        local saved=positions[a.id]
        if saved and saved.stars==a.stars then return saved.position end
        return 2147483647
    end
    table.sort(ordered,function(a,b)
        if a.stars~=b.stars then return (a.stars or 0)>(b.stars or 0) end
        local ap,bp=position(a),position(b)
        if ap~=bp then return ap<bp end
        return a.id<b.id
    end)
    return ordered
end

local function stage_order(ordered,rating)
    local f=openfile(order_path..".tmp","wb")
    for _,a in ipairs(ordered) do
        local stars=rating[a.id] or a.stars
        assert(f:write(stars..","..#a.id..":"..a.id))
    end
    assert(f:close())
end

local function enabled(value)
    return value==true or (type(value)=="number" and value~=0)
end

local function idle()
    if rb.audio("status")~=0 then fail("Stop playback before applying ratings") end
    if enabled(setting("tagcache_autoupdate")) then
        fail("Database Auto Update is on. Turn it off before applying.")
    end
    if enabled(rb.tagcache_is_in_ram()) then
        if enabled(setting("tagcache_ram")) then
            fail("Database Load to RAM is on. Turn it off and restart Rockbox.")
        end
        fail("Database is still in RAM. Restart Rockbox with Load to RAM off.")
    end
    if rb.file_exists(db.."tmp.tcd") then fail("Finish database update first") end
end
local function apply(rating,albums,journal,ordered)
    idle()
    local now,tracks,h,n=catalog()
    assert(same_catalog(albums,now),"Library changed during ranking")
    for i,a in ipairs(albums) do
        assert(a.stars==now[i].stars,"Track ratings changed. Reopen Rankmatic.")
    end
    local f,h2=master()
    assert(h==h2,"Database changed")
    local stage=index..".rank-new"
    local backup=root.."before-ratings.tcd"
    local out=openfile(stage,"wb")
    local old=openfile(backup..".tmp","wb")
    assert(out:write(h))
    assert(old:write(h))
    for i=1,n do
        local r=readn(f,96)
        assert(old:write(r))
        if tracks[i] and rating[tracks[i].id] then
            local flags=r:byte(93)
            if div(flags,4)%2==0 then flags=flags+4 end
            r=r:sub(1,64)..string.char(rating[tracks[i].id],0,0,0)..r:sub(69,92)..string.char(flags)..r:sub(94)
        end
        assert(out:write(r))
    end
    assert(out:close())
    assert(old:close())
    assert(f:close())
    local current=openfile(index,"rb")
    old=openfile(backup..".tmp","rb")
    repeat
        local a,b=current:read(4096),old:read(4096)
        assert(a==b,"Database changed. Restart plugin.")
    until not a or #a==0
    assert(current:close())
    assert(old:close())
    idle()
    stage_order(ordered,rating)
    assert(os.rename(backup..".tmp",backup))
    assert(os.rename(stage,index),"Could not install rated database")
    if not os.rename(order_path..".tmp",order_path) then
        fail("Ratings applied, but could not save exact order")
    end
    if journal then archive_choices(journal) end
    rb.splash(3*rb.HZ,"Album ratings applied")
end
local function play_album(album)
    local songs={}
    for _,song in ipairs(album.songs) do
        if not song.path:find("[\r\n]") and rb.file_exists(song.path) then
            songs[#songs+1]=song
        end
    end
    if #songs==0 then
        rb.splash(2*rb.HZ,"No playable tracks found")
        return
    end
    table.sort(songs,function(a,b)
        local ad,bd=math.max(1,a.disc),math.max(1,b.disc)
        if ad~=bd then return ad<bd end
        if a.number~=b.number then return a.number<b.number end
        return a.path<b.path
    end)
    local filename="album.m3u8"
    local f=openfile(root..filename..".tmp","wb")
    for _,song in ipairs(songs) do assert(f:write(song.path,"\n")) end
    assert(f:close())
    stop_preview()
    rb.audio("stop")
    assert(os.rename(root..filename..".tmp",root..filename))
    assert(rb.playlist("create",root:sub(1,-2),filename)==0
        and rb.playlist("amount")==#songs,"Could not load album playlist")
    rb.playlist("start",0,0,0)
end

local function set_rank(album,seeds,albums)
    local places={}
    for i,a in ipairs(seeds) do places[i]=i..". Before "..a.name end
    places[#seeds+1]=(#seeds+1)..". Last"
    local position=menu("Set rank: "..album.name,places)
    if not position then return end
    if menu("Set "..album.name.." to #"..position,{"Apply rank","Cancel"})~=1 then return end
    local ordered={}
    for i,a in ipairs(seeds) do ordered[i]=a end
    table.insert(ordered,position,album)
    apply(ratings(ordered,seeds),albums,nil,ordered)
end

local function rank(mode,albums)
    local targets,seeds={},{}
    local journal=root..({"choices-edit","choices","choices-unranked"})[mode]
    local ranked=ranked_albums(albums)
    local action
    if mode==1 then
        local names={}
        for i,a in ipairs(ranked) do
            local label=a.stars and (i..". ["..a.stars.."] ") or "Unranked: "
            names[i]=label..a.name.." / "..a.who
        end
        local picked=menu("View/edit ranking",names)
        if not picked then return false end
        targets[1]=ranked[picked]
        action=menu(targets[1].name,{"Play album","Re-rank album","Manually set rank"})
        if not action then return true end
        if action==1 then
            play_album(targets[1])
            return true
        end
    else
        for _,a in ipairs(albums) do
            if mode==2 or not a.stars then targets[#targets+1]=a end
        end
    end
    if mode~=2 then
        for _,a in ipairs(ranked) do
            if a.stars and a~=targets[1] then seeds[#seeds+1]=a end
        end
    end
    if action==3 then
        set_rank(targets[1],seeds,albums)
        return true
    end
    if #targets==0 then
        rb.splash(2*rb.HZ,"All albums have a rating")
        return false
    end
    if mode==1 and rb.file_exists(journal) then
        local old=read_choices(journal)
        if not same_catalog(old,targets) then archive_choices(journal) end
    end
    if rb.file_exists(journal) then
        local action=menu("Saved ranking",{"Resume comparisons","Start over"})
        if not action then return true end
        if action==2 then archive_choices(journal) end
    end
    if mode==1 and #seeds==0 then
        local stars=menu("No rated albums to compare",{"1 star","2 stars","3 stars","4 stars","5 stars"})
        if stars then apply({[targets[1].id]=stars},albums,nil,targets) end
    else
        local ordered=replay(targets,seeds,journal)
        if ordered then apply(ratings(ordered,seeds),albums,journal,ordered) end
    end
    return true
end

local function reconcile_library(albums)
    local journal=root.."choices"
    reconcile(journal,albums,{})
    local ranked,unranked={},{}
    local by_id={}
    for _,a in ipairs(ranked_albums(albums)) do
        by_id[a.id]=a
        if a.stars then ranked[#ranked+1]=a end
    end
    for _,a in ipairs(albums) do
        if not a.stars then unranked[#unranked+1]=a end
    end
    reconcile(root.."choices-unranked",unranked,ranked)
    local edit=root.."choices-edit"
    if rb.file_exists(edit) then
        local old=read_choices(edit)
        local target=old[1] and by_id[old[1].id]
        local seeds={}
        for _,a in ipairs(ranked) do
            if a~=target then seeds[#seeds+1]=a end
        end
        reconcile(edit,target and {target} or {},seeds)
    end
end

local function run()
    local custom=setting("tagcache_db_path")
    if custom and custom~="" and custom~="/.rockbox" then fail("Requires default database path") end
    rb.splash(1,"Reading album database")
    reconcile_library(catalog())
    while true do
        local mode=menu("Rankmatic",{"View/edit ranking","Rank all albums","Rank unranked albums"})
        if not mode then return end
        repeat
            local albums=catalog()
            if #albums==0 then fail("No albums in database") end
        until not rank(mode,albums) or mode~=1
    end
end
math.randomseed(rb.current_tick())
local ok,err=pcall(run)
stop_preview()
if not ok then rb.splash(5*rb.HZ,tostring(err)) end
