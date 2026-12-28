fn main() {
    println!("cargo:rerun-if-changed=assets/icon.ico");
    #[cfg(target_os = "windows")]
    {
        let mut res = winresource::WindowsResource::new();
        res.set_icon("assets/icon.ico");
        res.set("ProductName", "egdata.app");
        res.set("FileDescription", "egdata.app Desktop");
        res.set("CompanyName", "egdata.app");
        res.set("InternalName", "egdata.app");
        res.set("OriginalFilename", "egdata.app.exe");
        if let Err(err) = res.compile() {
            println!("cargo:warning=Failed to embed Windows resources: {err}");
        }
    }
}
