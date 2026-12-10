local loaded, marker = pcall(reskate.package.read_json, 'smb2-installed.json')
if not loaded or not marker then
    reskate.menu.page('Monkey Ball 2',function(ui)
        ui:heading('Import Super Monkey Ball 2')
        ui:note('Run the SMB2 importer with your USA ISO, RVZ or CISO, then install its generated MonkeyBall.zip. Setup instructions are in the mod README.')
    end)
    return
end
return require('monkeyball')
