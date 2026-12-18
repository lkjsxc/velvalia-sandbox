//! The rustc-only conformance host. Source programs receive capabilities but
//! cannot construct them; only the wrapper calls enter with the language entry.
#![allow(unexpected_cfgs)]
use std::boxed::Box;
use std::cell::Cell;
use std::os::fd::AsRawFd;
use std::os::unix::ffi::OsStrExt;
use std::rc::Rc;
use std::string::ToString;
use std::vec::Vec;

pub struct TcpPort { port: u16 }
/// Private affine entry authority; Rc also keeps the witness non-Send/non-Sync.
pub struct TemporaryFiles { _seal: Rc<()> }
impl TemporaryFiles {
    pub fn temporary_file(&mut self) -> Result<File, i64> {
        Ok(File { handle: files::world_file(0)? })
    }
}

pub struct World {
    arguments: Vec<Vec<u8>>,
    status: Rc<Cell<u8>>,
}
pub struct Arguments { arguments: Vec<Vec<u8>> }
pub struct Environment { name: Vec<u8> }
pub struct ExitStatus { status: Rc<Cell<u8>> }
impl Arguments {
    pub fn args(&mut self) -> Vec<Vec<u8>> { self.arguments.clone() }
    pub fn __velvalia_arg_count(&mut self) -> usize { self.arguments.len() }
    pub fn __velvalia_arg_len(&mut self, index: usize) -> usize { self.arguments[index].len() }
    pub fn __velvalia_arg_copy(&mut self, index: usize, bytes: &mut [u8]) -> usize {
        let count = bytes.len().min(self.arguments[index].len());
        bytes[..count].copy_from_slice(&self.arguments[index][..count]);
        count
    }
}
impl Environment {
    pub fn get(&mut self) -> Option<Vec<u8>> {
        std::env::var_os(std::ffi::OsStr::from_bytes(&self.name)).map(|value| value.as_os_str().as_bytes().to_vec())
    }
    pub fn __velvalia_len(&mut self) -> i64 { self.get().map_or(-1, |value| value.len() as i64) }
    pub fn __velvalia_copy(&mut self, bytes: &mut [u8]) -> usize {
        let value = self.get().unwrap_or_default();
        let count = bytes.len().min(value.len());
        bytes[..count].copy_from_slice(&value[..count]);
        count
    }
}
impl ExitStatus {
    pub fn set_status(&mut self, value: u8) { self.status.set(value); }
}

pub struct Stdout {
    _seal: (),
}
pub struct Stdin {
    _seal: (),
}
pub struct Stderr {
    _seal: (),
}
pub struct Directory {
    handle: std::fs::File,
}
pub struct ReadDirectory { handle: std::fs::File }
pub struct ReadFile { handle: std::fs::File }
// Foreign authority is supplied only by the native or descriptor-broker entry.
// The optional Rust witness has no grant constructor and fails closed if used.
pub struct ForeignCommand { _seal: () }
pub struct ForeignSession { _seal: () }
impl ForeignSession {
    pub fn __velvalia_exchange(&mut self, _request: &[u8], _response: &mut [u8], _duration: usize) -> i64 { -38 }
    pub fn __velvalia_finish(&mut self, _duration: usize) -> i64 { -38 }
}
pub struct NullDevice { _seal: () }
impl ForeignCommand {
    pub fn __velvalia_start(&mut self, _root: &mut ReadDirectory, _sink: &mut NullDevice, _arguments: &[u8], _duration: usize) -> Result<ForeignSession, i64> { Err(38) }
    pub fn run(&mut self, _root: &mut ReadDirectory, _sink: &mut NullDevice, _arguments: &[Vec<u8>], _duration: usize) -> Result<ReadFile, i64> { Err(38) }
    pub fn __velvalia_run(&mut self, _root: &mut ReadDirectory, _sink: &mut NullDevice, _arguments: &[u8], _duration: usize) -> Result<ReadFile, i64> { Err(38) }
    pub fn __velvalia_image(&mut self) -> Result<ReadFile, i64> { Err(38) }
    pub fn image(&mut self) -> Result<ReadFile, i64> { Err(38) }
}
impl ReadDirectory {
    pub fn open(&mut self, path: &str) -> Result<ReadFile, i64> {
        self.__velvalia_open(&files::path_bytes(path)?)
    }
    pub fn __velvalia_open(&mut self, path: &[u8]) -> Result<ReadFile, i64> {
        Ok(ReadFile { handle: files::open_regular(&self.handle, path)? })
    }
    pub fn open_directory(&mut self, path: &str) -> Result<ReadDirectory, i64> {
        self.__velvalia_open_directory(&files::path_bytes(path)?)
    }
    pub fn __velvalia_open_directory(&mut self, path: &[u8]) -> Result<ReadDirectory, i64> {
        Ok(ReadDirectory { handle: files::open_subdirectory(&self.handle, path)? })
    }
    pub fn list(&mut self) -> Result<Vec<Vec<u8>>, i64> {
        let mut readable = Directory { handle: self.handle.try_clone().map_err(files::error)? };
        readable.list()
    }
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 {
        count(files::read_directory(self.handle.as_raw_fd(), bytes))
    }
    pub fn __velvalia_rewind(&mut self) -> i64 {
        files::rewind(self.handle.as_raw_fd()).map_or_else(|e| -e, |()| 0)
    }
}
impl ReadFile {
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 { count(self.read(bytes)) }
    pub fn read(&mut self, bytes: &mut [u8]) -> Result<usize, i64> { files::read(self.handle.as_raw_fd(), bytes) }
    pub fn read_to_end(&mut self) -> Result<Vec<u8>, i64> { files::read_to_end(self.handle.as_raw_fd()) }
    pub fn modified_nanoseconds(&mut self) -> Result<usize, i64> { files::modified(&self.handle) }
}
pub struct File {
    handle: Option<std::fs::File>,
}

pub struct Listener {
    handle: std::fs::File,
}
pub struct Readiness {
    handle: std::fs::File,
}
pub struct Connector {
    address: [u8; 16],
}
pub struct Entropy { _seal: () }
pub struct Stop { handle: std::fs::File, requested: bool }
impl World {
    pub fn entropy(&mut self) -> Entropy { Entropy { _seal: () } }
    pub fn stop(&mut self) -> Result<Stop, i64> {
        Ok(Stop { handle: files::stop_channel()?, requested: false })
    }
    pub fn readiness(&mut self) -> Result<Readiness, i64> {
        Ok(Readiness { handle: files::create_readiness()? })
    }
    pub fn tcp_port(&mut self, port: u16) -> Result<TcpPort, i64> {
        if port == 0 { Err(22) } else { Ok(TcpPort { port }) }
    }
    pub fn connector(&mut self, address: &str, port: u16) -> Result<Connector, i64> {

        let mut bytes = [0u8; 16];
        bytes[0] = 2;
        bytes[2..4].copy_from_slice(&port.to_be_bytes());
        let mut parts = address.split('.');
        for part in 0..4 {
            let text = parts.next().ok_or(22i64)?;
            if text.is_empty() { return Err(22); }
            let mut value = 0u16;
            for byte in text.bytes() {
                if !byte.is_ascii_digit() { return Err(22); }
                value = value * 10 + u16::from(byte - b'0');
                if value > 255 { return Err(22); }
            }
            bytes[4 + part] = value as u8;
        }
        if parts.next().is_some() { return Err(22); }
        self.__velvalia_connector(&bytes)
    }
    pub fn __velvalia_connector(&mut self, address: &[u8]) -> Result<Connector, i64> {
        if address.len() != 16 || address[0] != 2 || address[1] != 0
            || address[8..].iter().any(|byte| *byte != 0) {
            return Err(22);
        }
        let mut value = [0u8; 16];
        value.copy_from_slice(address);
        Ok(Connector { address: value })
    }

    pub fn listen(&mut self, address: &str, port: u16) -> Result<Listener, i64> {
        let mut bytes = [0u8; 16];
        bytes[0] = 2;
        bytes[2..4].copy_from_slice(&port.to_be_bytes());
        let mut parts = address.split('.');
        for part in 0..4 {
            let text = parts.next().ok_or(22i64)?;
            if text.is_empty() { return Err(22); }
            let mut value = 0u16;
            for byte in text.bytes() {
                if !byte.is_ascii_digit() { return Err(22); }
                value = value * 10 + u16::from(byte - b'0');
                if value > 255 { return Err(22); }
            }
            bytes[4 + part] = value as u8;
        }
        if parts.next().is_some() { return Err(22); }
        self.__velvalia_listen(&bytes)
    }
    pub fn __velvalia_listen(&mut self, address: &[u8]) -> Result<Listener, i64> {
        Ok(Listener { handle: files::listen(address)? })
    }
}
impl Entropy {
    pub fn fill(&mut self, bytes: &mut [u8]) -> Result<(), i64> { files::random_bytes(bytes) }
}
impl Stop {
    pub fn requested(&mut self) -> Result<bool, i64> {
        if !self.requested { self.requested = files::consume_stop(self.handle.as_raw_fd())?; }
        Ok(self.requested)
    }
    pub fn target(&mut self) -> Result<u32, i64> { files::signal_target() }
}
impl Readiness {
    pub fn watch_stop(&mut self, stop: &mut Stop, token: usize) -> Result<(), i64> {
        files::watch(self.handle.as_raw_fd(), stop.handle.as_raw_fd(), token, 1)
    }
    pub fn unwatch_stop(&mut self, stop: &mut Stop) -> Result<(), i64> {
        files::unwatch(self.handle.as_raw_fd(), stop.handle.as_raw_fd())
    }
    pub fn watch_file(&mut self, file: &mut File, token: usize, interest: u8) -> Result<(), i64> {
        files::watch(self.handle.as_raw_fd(), file.descriptor(), token, interest)
    }
    pub fn watch_listener(&mut self, listener: &mut Listener, token: usize) -> Result<(), i64> {
        files::watch(self.handle.as_raw_fd(), listener.handle.as_raw_fd(), token, 1)
    }
    pub fn unwatch_file(&mut self, file: &mut File) -> Result<(), i64> {
        files::unwatch(self.handle.as_raw_fd(), file.descriptor())
    }
    pub fn unwatch_listener(&mut self, listener: &mut Listener) -> Result<(), i64> {
        files::unwatch(self.handle.as_raw_fd(), listener.handle.as_raw_fd())
    }
    pub fn wait(&mut self, _clock: &mut Clock, deadline_ns: usize) -> Result<Vec<(usize, u8)>, i64> {
        files::wait_events(self.handle.as_raw_fd(), deadline_ns)
    }
}
impl TcpPort {
    pub fn connector(&mut self, address: &str) -> Result<Connector, i64> {
        let mut bytes = [0u8; 4];
        let mut parts = address.split('.');
        for part in 0..4 {
            let text = parts.next().ok_or(22i64)?;
            if text.is_empty() { return Err(22); }
            let mut value = 0u16;
            for byte in text.bytes() {
                if !byte.is_ascii_digit() { return Err(22); }
                value = value * 10 + u16::from(byte - b'0');
                if value > 255 { return Err(22); }
            }
            bytes[part] = value as u8;
        }
        if parts.next().is_some() { return Err(22); }
        self.__velvalia_connector(&bytes)
    }
    pub fn __velvalia_connector(&mut self, host: &[u8]) -> Result<Connector, i64> {
        if host.len() != 4 { return Err(22); }
        let mut address = [0u8; 16];
        address[0] = 2;
        address[2..4].copy_from_slice(&self.port.to_be_bytes());
        address[4..8].copy_from_slice(host);
        Ok(Connector { address })
    }
}
impl Connector {
    pub fn connect_deadline(&mut self, deadline: usize) -> Result<File, i64> {
        Ok(File { handle: Some(files::connect_deadline(&self.address, deadline)?) })
    }

    pub fn connect(&mut self) -> Result<File, i64> {
        Ok(File { handle: Some(files::connect(&self.address)?) })
    }
    pub fn __velvalia_connect(&mut self) -> Result<File, i64> {
        self.connect()
    }
}
impl Listener {
    pub fn set_nonblocking(&mut self, enabled: bool) -> Result<(), i64> {
        files::set_nonblocking(self.handle.as_raw_fd(), enabled)
    }

    pub fn accept(&mut self) -> Result<File, i64> {
        Ok(File { handle: Some(files::accept(self.handle.as_raw_fd())?) })
    }
    pub fn accept_nodelay(&mut self) -> Result<File, i64> {
        let handle = files::accept(self.handle.as_raw_fd())?;
        files::set_nodelay(handle.as_raw_fd())?;
        Ok(File { handle: Some(handle) })
    }
    pub fn __velvalia_accept(&mut self) -> Result<File, i64> {
        self.accept()
    }
    pub fn port(&mut self) -> Result<u16, i64> {
        let mut address = [0u8; 16];
        files::listener_address(self.handle.as_raw_fd(), &mut address)?;
        if address[0] != 2 || address[1] != 0 { return Err(22); }
        Ok(u16::from_be_bytes([address[2], address[3]]))
    }
    pub fn __velvalia_address(&mut self, address: &mut [u8]) -> i64 {
        files::listener_address(self.handle.as_raw_fd(), address).map_or_else(|error| -error, |()| 0)
    }
}

impl World {
    pub fn stdout(&mut self) -> Stdout {
        Stdout { _seal: () }
    }
    pub fn stdin(&mut self) -> Stdin {
        Stdin { _seal: () }
    }
    pub fn stderr(&mut self) -> Stderr {
        Stderr { _seal: () }
    }
    pub fn args(&mut self) -> Vec<Vec<u8>> {
        self.arguments.clone()
    }
    pub fn __velvalia_arg_count(&mut self) -> usize {
        self.arguments.len()
    }
    pub fn __velvalia_arg_len(&mut self, index: usize) -> usize {
        self.arguments[index].len()
    }
    pub fn __velvalia_arg_copy(&mut self, index: usize, bytes: &mut [u8]) -> usize {
        let argument = &self.arguments[index];
        let count = argument.len().min(bytes.len());
        bytes[..count].copy_from_slice(&argument[..count]);
        count
    }
    pub fn directory(&mut self, path: &str) -> Result<Directory, i64> {
        self.__velvalia_directory(&files::path_bytes(path)?)
    }
    pub fn __velvalia_directory(&mut self, path: &[u8]) -> Result<Directory, i64> {
        Ok(Directory {
            handle: files::open_directory(path)?,
        })
    }
    pub fn open_executable(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_open_executable(&files::path_bytes(path)?)
    }
    pub fn __velvalia_open_executable(&mut self, path: &[u8]) -> Result<File, i64> {
        Ok(File { handle: Some(files::open_executable(path)?) })
    }
    pub fn set_exit_status(&mut self, status: u8) {
        self.status.set(status);
    }
}
impl Stdout {
    pub fn write(&mut self, bytes: &[u8]) {
        if files::write_all(1, bytes).is_err() {
            trap("R0007");
        }
    }
}
impl Stderr {
    pub fn write(&mut self, bytes: &[u8]) {
        if files::write_all(2, bytes).is_err() {
            trap("R0007");
        }
    }
}
impl Stdin {
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 {
        count(files::read(0, bytes))
    }
    pub fn read(&mut self, bytes: &mut [u8]) -> Result<usize, i64> {
        files::read(0, bytes)
    }
    pub fn read_to_end(&mut self) -> Result<Vec<u8>, i64> {
        files::read_to_end(0)
    }
}
pub fn directory_identity(directory: &mut Directory) -> Result<[u8; 16], i64> {
    let mut bytes = [0u8; 16];
    let status = directory.__velvalia_identity(&mut bytes);
    if status < 0 { Err(-status) } else { Ok(bytes) }
}
impl Directory {
    pub fn __velvalia_identity(&mut self, bytes: &mut [u8]) -> i64 {
        files::directory_identity(&self.handle, bytes).map_or_else(|error| -error, |()| 0)
    }
    fn descriptor(&self) -> i32 {
        self.handle.as_raw_fd()
    }
    pub fn open(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_open(&files::path_bytes(path)?, false)
    }
    pub fn create(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_open(&files::path_bytes(path)?, true)
    }
    pub fn create_private(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_create_private(&files::path_bytes(path)?)
    }
    pub fn __velvalia_create_private(&mut self, path: &[u8]) -> Result<File, i64> {
        Ok(File { handle: Some(files::open_private(&self.handle, path)?) })
    }
    pub fn create_new(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_create_new(&files::path_bytes(path)?)
    }
    pub fn open_append(&mut self, path: &str) -> Result<File, i64> {
        self.__velvalia_open_append(&files::path_bytes(path)?)
    }
    pub fn __velvalia_create_new(&mut self, path: &[u8]) -> Result<File, i64> {
        Ok(File { handle: Some(files::open_storage(&self.handle, path, false)?) })
    }
    pub fn __velvalia_open_append(&mut self, path: &[u8]) -> Result<File, i64> {
        Ok(File { handle: Some(files::open_storage(&self.handle, path, true)?) })
    }
    pub fn sync(&mut self) -> Result<(), i64> {
        let file = files::open_file(&self.handle, b".\0", false)?;
        files::sync_file(file.as_raw_fd())
    }
    pub fn __velvalia_open(&mut self, path: &[u8], create: bool) -> Result<File, i64> {
        Ok(File {
            handle: Some(files::open_file(&self.handle, path, create)?),
        })
    }
}
impl File {
    pub fn seek(&mut self, offset: i64, whence: u8) -> Result<usize, i64> { files::seek(self.descriptor(), offset, whence) }
    pub fn modified_nanoseconds(&mut self) -> Result<usize, i64> { files::modified(self.handle.as_ref().ok_or(9i64)?) }
    pub fn set_private(&mut self) -> Result<(), i64> { files::private_file(self.descriptor()) }
    pub fn sync(&mut self) -> Result<(), i64> {
        files::sync_file(self.descriptor())
    }
    pub fn truncate(&mut self, length: usize) -> Result<(), i64> {
        files::truncate_file(self.descriptor(), length)
    }
    pub fn lock_wait(&mut self) -> Result<(), i64> { files::lock_file_wait(self.descriptor()) }
    pub fn lock_exclusive(&mut self) -> Result<(), i64> {
        files::lock_file_exclusive(self.descriptor())
    }
    pub fn set_nonblocking(&mut self, enabled: bool) -> Result<(), i64> {
        files::set_nonblocking(self.descriptor(), enabled)
    }
    fn descriptor(&self) -> i32 {

        self.handle.as_ref().map_or(-1, |file| file.as_raw_fd())
    }
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 {
        count(self.read(bytes))
    }
    pub fn __velvalia_write(&mut self, bytes: &[u8]) -> i64 {
        count(self.write(bytes))
    }
    pub fn read(&mut self, bytes: &mut [u8]) -> Result<usize, i64> {
        files::read(self.descriptor(), bytes)
    }
    pub fn write(&mut self, bytes: &[u8]) -> Result<usize, i64> {
        files::write(self.descriptor(), bytes)
    }
    pub fn read_to_end(&mut self) -> Result<Vec<u8>, i64> {
        files::read_to_end(self.descriptor())
    }
    pub fn write_all(&mut self, bytes: &[u8]) -> Result<(), i64> {
        files::write_all(self.descriptor(), bytes)
    }
}

pub struct Process {
    _seal: (),
}
pub struct Clock {
    _seal: (),
}
pub struct Child {
    handle: Option<std::process::Child>,
}
impl Drop for Child {
    fn drop(&mut self) {
        if let Some(child) = self.handle.as_mut() {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}
impl World {
    pub fn process(&mut self) -> Process {
        Process { _seal: () }
    }
    pub fn clock(&mut self) -> Clock {
        Clock { _seal: () }
    }
    pub fn __velvalia_file(&mut self, kind: u8) -> Result<File, i64> {
        Ok(File {
            handle: files::world_file(kind)?,
        })
    }
    pub fn temporary_file(&mut self) -> Result<File, i64> {
        self.__velvalia_file(0)
    }
    pub fn stdin_file(&mut self) -> Result<File, i64> {
        self.__velvalia_file(1)
    }
    pub fn stdout_file(&mut self) -> Result<File, i64> {
        self.__velvalia_file(2)
    }
    pub fn stderr_file(&mut self) -> Result<File, i64> {
        self.__velvalia_file(3)
    }
    pub fn executable(&mut self) -> Result<File, i64> {
        self.__velvalia_file(4)
    }
}
impl Clock {
    pub fn unix_seconds(&mut self) -> Result<i64, i64> { files::realtime_seconds() }
    pub fn unix_nanoseconds(&mut self) -> Result<usize, i64> { files::realtime_nanoseconds() }
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 {
        files::monotonic_time(bytes).map_or_else(|e| -e, |()| 0)
    }
    pub fn nanoseconds(&mut self) -> Result<usize, i64> {
        let mut bytes = [0u8; 16];
        files::monotonic_time(&mut bytes)?;
        Ok(
            usize::from_le_bytes(bytes[..8].try_into().unwrap()) * 1_000_000_000
                + usize::from_le_bytes(bytes[8..].try_into().unwrap()),
        )
    }
}
impl Process {
    pub fn __velvalia_spawn(
        &mut self,
        executable: &File,
        arguments: &[u8],
        input: &File,
        output: &File,
        errors: &File,
        result: &File,
    ) -> Result<Child, i64> {
        Ok(Child {
            handle: Some(files::spawn_process(
                executable.handle.as_ref().ok_or(9)?,
                arguments,
                [
                    input.handle.as_ref(),
                    output.handle.as_ref(),
                    errors.handle.as_ref(),
                    result.handle.as_ref(),
                ],
            )?),
        })
    }
    pub fn spawn_file(
        &mut self,
        executable: &File,
        arguments: &[Vec<u8>],
        input: &File,
        output: &File,
        errors: &File,
        result: &File,
    ) -> Result<Child, i64> {
        let mut bytes = b"velvalia\0".to_vec();
        for argument in arguments {
            if argument.contains(&0) {
                return Err(22);
            }
            bytes.extend_from_slice(argument);
            bytes.push(0);
        }
        self.__velvalia_spawn(executable, &bytes, input, output, errors, result)
    }
}
impl Child {
    pub fn request_stop(&mut self) -> Result<(), i64> {
        let child = self.handle.as_ref().ok_or(10i64)?;
        files::request_stop(child.id())
    }
    pub fn __velvalia_wait(&mut self, nonblocking: bool) -> i64 {
        let Some(child) = self.handle.as_mut() else {
            return -10;
        };
        match files::wait_process(child, nonblocking) {
            Err(error) => -error,
            Ok(None) => 0,
            Ok(Some(status)) => {
                self.handle = None;
                status + 1
            }
        }
    }
    pub fn __velvalia_terminate(&mut self) -> i64 {
        let Some(child) = self.handle.as_mut() else {
            return -10;
        };
        child.kill().map_or_else(|e| -files::error(e), |()| 0)
    }
    pub fn wait(&mut self) -> Result<i64, i64> {
        let status = self.__velvalia_wait(false);
        if status < 0 {
            Err(-status)
        } else {
            Ok(files::process_status(status - 1))
        }
    }
    pub fn try_wait(&mut self) -> Result<Option<i64>, i64> {
        let status = self.__velvalia_wait(true);
        if status < 0 {
            Err(-status)
        } else if status == 0 {
            Ok(None)
        } else {
            Ok(Some(files::process_status(status - 1)))
        }
    }
    pub fn terminate(&mut self) -> Result<(), i64> {
        let status = self.__velvalia_terminate();
        if status < 0 { Err(-status) } else { Ok(()) }
    }
}
impl File {
    pub fn __velvalia_rewind(&mut self) -> i64 {
        files::rewind(self.descriptor()).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_seal(&mut self) -> i64 {
        files::seal(self.descriptor()).map_or_else(|e| -e, |()| 0)
    }
    pub fn seal(&mut self) -> Result<(), i64> { files::seal(self.descriptor()) }
    pub fn __velvalia_executable(&mut self) -> i64 {
        files::executable(self.descriptor()).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_duplicate(&mut self) -> Result<File, i64> {
        Ok(File {
            handle: self.handle.as_ref().map(files::duplicate).transpose()?,
        })
    }
    pub fn __velvalia_readonly(&mut self) -> Result<File, i64> {
        Ok(File {
            handle: self.handle.as_ref().map(files::readonly).transpose()?,
        })
    }
    pub fn readonly(&mut self) -> Result<File, i64> {
        self.__velvalia_readonly()
    }
    pub fn duplicate(&mut self) -> Result<File, i64> {
        self.__velvalia_duplicate()
    }
    pub fn rewind(&mut self) -> Result<(), i64> {
        files::rewind(self.descriptor())
    }
    pub fn set_executable(&mut self) -> Result<(), i64> {
        files::executable(self.descriptor())
    }
}
impl Directory {
    pub fn __velvalia_open_directory(&mut self, path: &[u8]) -> Result<Directory, i64> {
        Ok(Directory {
            handle: files::open_subdirectory(&self.handle, path)?,
        })
    }
    pub fn open_directory(&mut self, path: &str) -> Result<Directory, i64> {
        self.__velvalia_open_directory(&files::path_bytes(path)?)
    }
    pub fn __velvalia_read(&mut self, bytes: &mut [u8]) -> i64 {
        count(files::read_directory(self.descriptor(), bytes))
    }
    pub fn __velvalia_rewind(&mut self) -> i64 {
        files::rewind(self.descriptor()).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_create_directory(&mut self, name: &[u8]) -> i64 {
        files::create_directory(&self.handle, name).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_remove(&mut self, name: &[u8], directory: bool) -> i64 {
        files::remove_entry(&self.handle, name, directory).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_rename(&mut self, old: &[u8], to: &mut Directory, new: &[u8]) -> i64 {
        files::rename_entry(&self.handle, old, &to.handle, new).map_or_else(|e| -e, |()| 0)
    }
    pub fn __velvalia_rename_new(&mut self, old: &[u8], new: &[u8]) -> i64 {
        files::rename_new_entry(&self.handle, old, new).map_or_else(|e| -e, |()| 0)
    }
    pub fn rename_new(&mut self, old: &str, new: &str) -> Result<(), i64> {
        files::rename_new_entry(&self.handle, &files::path_bytes(old)?, &files::path_bytes(new)?)
    }
    pub fn __velvalia_open_regular(&mut self, name: &[u8]) -> Result<File, i64> {
        Ok(File { handle: Some(files::open_regular_basename(&self.handle, name)?) })
    }
    pub fn open_regular(&mut self, name: &str) -> Result<File, i64> {
        self.__velvalia_open_regular(&files::path_bytes(name)?)
    }
    fn parent(&mut self, path: &str) -> Result<(Directory, Vec<u8>), i64> {
        let split = path.rfind('/').map_or(0, |at| at + 1);
        let parent = if split == 0 { "." } else { &path[..split] };
        let name = &path[split..];
        if name.is_empty() || name == "." || name == ".." {
            return Err(22);
        }
        let owner = self.open_directory(parent)?;
        Ok((owner, files::path_bytes(name)?))
    }
    pub fn create_directory(&mut self, path: &str) -> Result<(), i64> {
        let (parent, name) = self.parent(path)?;
        files::create_directory(&parent.handle, &name)
    }
    pub fn remove(&mut self, path: &str) -> Result<(), i64> {
        let (parent, name) = self.parent(path)?;
        files::remove_entry(&parent.handle, &name, false)
    }
    pub fn remove_directory(&mut self, path: &str) -> Result<(), i64> {
        let (parent, name) = self.parent(path)?;
        files::remove_entry(&parent.handle, &name, true)
    }
    pub fn rename(&mut self, old: &str, new: &str) -> Result<(), i64> {
        let (from, old) = self.parent(old)?;
        let (to, new) = self.parent(new)?;
        files::rename_entry(&from.handle, &old, &to.handle, &new)
    }
    pub fn list(&mut self) -> Result<Vec<Vec<u8>>, i64> {
        let directory = self.open_directory(".")?;
        let mut bytes = [0u8; 8192];
        let mut names = Vec::new();
        loop {
            let count = files::read_directory(directory.handle.as_raw_fd(), &mut bytes)?;
            if count == 0 {
                return Ok(names);
            }
            let mut at = 0;
            while at < count {
                if count - at < 20 {
                    return Err(5);
                }
                let record = u16::from_le_bytes([bytes[at + 16], bytes[at + 17]]) as usize;
                if record < 20 || record > count - at {
                    return Err(5);
                }
                let name = bytes[at + 19..at + record]
                    .split(|b| *b == 0)
                    .next()
                    .unwrap();
                if name != b"." && name != b".." {
                    names.push(name.to_vec());
                }
                at += record;
            }
        }
    }
}

fn count(result: Result<usize, i64>) -> i64 {
    match result {
        Ok(count) => count as i64,
        Err(error) => -error,
    }
}

#[cfg(velvalia_control)]
fn control(code: u64, status: u8) {
    let mut bytes = [0u8; 24];
    bytes[..8].copy_from_slice(&code.to_le_bytes());
    bytes[16..].copy_from_slice(&u64::from(status).to_le_bytes());
    let _ = files::write_all(3, &bytes);
}
#[cfg(not(velvalia_control))]
fn control(_code: u64, _status: u8) {}

#[allow(clippy::exit)]
fn trap(code: &str) -> ! {
    let number = code
        .strip_prefix('R')
        .and_then(|digits| digits.parse::<u64>().ok())
        .unwrap_or(4);
    control(number, 0);
    #[cfg(not(velvalia_control))]
    {
        let message = std::format!("VELVALIA_RUST_TRAP {code}\n");
        // Legacy Rust helpers have no control pipe. A closed stderr must not
        // turn the language trap into a second Rust panic.
        let _ = files::write_all(2, message.as_bytes());
    }
    std::process::exit(101);
}

/// The test host owns fd3 only when compiled with --cfg velvalia_control. Its record
/// distinguishes a trap from arbitrary program stderr or a normal status101.
#[allow(clippy::exit)]
pub fn observe(entry: impl FnOnce() -> u8) {
    files::restore_closed_standard_streams();
    // The language traps without unwinding. The oracle hook exits before Rust
    // unwinds so output/destructor observations obey that declared departure.
    std::panic::set_hook(Box::new(|info| {
        let text = info.to_string();
        let kind = if text.contains("overflow") {
            "R0001"
        } else if text.contains("divide by zero") || text.contains("divisor of zero") {
            "R0002"
        } else if text.contains("index out of bounds")
            || text.contains("out of range for slice")
            || text.contains("slice index starts at")
            || text.contains("byte range starts at")
            || text.contains("is not a char boundary")
            || text.contains("is out of bounds for string")
        {
            "R0003"
        } else if text.contains("assertion") {
            "R0005"
        } else {
            "R0004"
        };
        trap(kind);
    }));
    let status = entry();
    control(0, status);
    if status != 0 {
        std::process::exit(i32::from(status));
    }
}

/// Oracle-only grant provisioning, separate from the tested source entry.
pub fn enter_temporary_files(entry: fn(TemporaryFiles, Stdout)) {
    observe(|| {
        entry(TemporaryFiles { _seal: Rc::new(()) }, Stdout { _seal: () });
        0
    });
}

pub fn enter(entry: fn(World)) {
    observe(|| {
        let status = Rc::new(Cell::new(0));
        let arguments = std::env::args_os()
            .skip(1)
            .map(|argument| argument.as_bytes().to_vec())
            .collect();
        entry(World {
            arguments,
            status: status.clone(),
        });
        status.get()
    });
}

/// The shared Linux x86-64 host boundary. Oracle harnesses paste this file as a
/// module; the IR-interpreter host imports the same helper rather than maintaining a
/// second path resolver. No source program can name descriptors or this module.
#[allow(unsafe_code)]
pub(crate) mod files {
    use std::ffi::CStr;
    use std::os::fd::{AsRawFd, FromRawFd};
    use std::sync::atomic::{AtomicU8, Ordering};
    use std::vec::Vec;

    unsafe extern "C" {
        fn syscall(number: i64, ...) -> i64;
        fn __errno_location() -> *mut i32;
    }

    // Rust startup replaces inherited closed stdio with /dev/null. Record the
    // Linux state before that bootstrap policy runs, then restore it once at
    // the host entry so Rust and standalone ELF expose the same capabilities.
    static CLOSED_STANDARD_STREAMS: AtomicU8 = AtomicU8::new(0);
    // 0: no successful Stop; 1: original SIGTERM clear; 2: original SIGTERM blocked.
    static STOP_MASK: AtomicU8 = AtomicU8::new(0);

    extern "C" fn remember_closed_standard_streams() {
        let mut mask = 0_u8;
        let mut descriptor = 0_i64;
        while descriptor < 3 {
            loop {
                let result = unsafe { syscall(72, descriptor, 1_i64, 0_i64) }; // F_GETFD
                if result >= 0 {
                    break;
                }
                let error = unsafe { *__errno_location() };
                if error == 4 {
                    continue;
                }
                if error == 9 {
                    mask |= 1_u8 << descriptor;
                }
                break;
            }
            descriptor += 1;
        }
        CLOSED_STANDARD_STREAMS.store(mask, Ordering::Relaxed);
    }

    #[used]
    #[unsafe(link_section = ".init_array")]
    static RECORD_STANDARD_STREAMS: extern "C" fn() = remember_closed_standard_streams;

    pub fn restore_closed_standard_streams() {
        let mask = CLOSED_STANDARD_STREAMS.swap(0, Ordering::Relaxed);
        let mut descriptor = 0_i64;
        while descriptor < 3 {
            if mask & (1_u8 << descriptor) != 0 {
                // close must not be retried, including after EINTR.
                unsafe { syscall(3, descriptor) };
            }
            descriptor += 1;
        }
    }

    #[repr(C)]
    struct OpenHow {
        flags: u64,
        mode: u64,
        resolve: u64,
    }

    fn retry(mut call: impl FnMut() -> i64) -> Result<i64, i64> {
        loop {
            let result = call();
            if result >= 0 {
                return Ok(result);
            }
            let error = i64::from(std::io::Error::last_os_error().raw_os_error().unwrap_or(5));
            if error != 4 {
                return Err(error);
            }
        }
    }

    fn path(path: &[u8]) -> Result<&CStr, i64> {
        CStr::from_bytes_with_nul(path).map_err(|_| 22)
    }

    pub fn path_bytes(path: &str) -> Result<Vec<u8>, i64> {
        if path.as_bytes().contains(&0) {
            return Err(22);
        }
        let mut bytes = path.as_bytes().to_vec();
        bytes.push(0);
        Ok(bytes)
    }

    fn owned(descriptor: i64) -> Result<std::fs::File, i64> {
        let descriptor = if descriptor < 3 {
            // Never retarget a standard stream which was closed by the operator.
            let promoted = retry(|| unsafe { syscall(72, descriptor, 1030_i64, 3_i64) });
            // Do not retry close: Linux releases ownership even on EINTR.
            unsafe { syscall(3, descriptor) };
            promoted?
        } else {
            descriptor
        };
        // Only a newly opened (or promoted) descriptor reaches this constructor.
        Ok(unsafe { std::fs::File::from_raw_fd(descriptor as i32) })
    }

    pub fn open_directory(bytes: &[u8]) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        // World explicitly chooses the root. O_PATH needs no read permission.
        let descriptor =
            retry(|| unsafe { syscall(257, -100_i64, path.as_ptr(), 0x290000_i64, 0_i64) })?;
        owned(descriptor)
    }

    pub fn open_executable(bytes: &[u8]) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        // Ordinary host resolution, as World.directory chooses a root.
        let descriptor =
            retry(|| unsafe { syscall(257, -100_i64, path.as_ptr(), 0x80000_i64, 0_i64) })?;
        owned(descriptor)
    }

    pub fn open_file(
        directory: &std::fs::File,
        bytes: &[u8],
        create: bool,
    ) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        let how = OpenHow {
            flags: if create { 0x80241 } else { 0x80000 },
            mode: if create { 0o666 } else { 0 },
            resolve: 0x0e, // RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_MAGICLINKS (rule B)
        };
        // No fallback: an older kernel reports ENOSYS instead of weakening
        // authority by resolving a path outside the held directory.
        let descriptor = retry(|| unsafe {
            syscall(
                437,
                i64::from(directory.as_raw_fd()),
                path.as_ptr(),
                &how as *const OpenHow,
                std::mem::size_of::<OpenHow>() as i64,
            )
        })?;
        owned(descriptor)
    }

    pub fn open_regular(directory: &std::fs::File, bytes: &[u8]) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        let how = OpenHow { flags: 0x280000, mode: 0, resolve: 0x0e };
        let identity = owned(retry(|| unsafe {
            syscall(437, i64::from(directory.as_raw_fd()), path.as_ptr(),
                &how as *const OpenHow, std::mem::size_of::<OpenHow>() as i64)
        })?)?;
        if !identity.metadata().map_err(error)?.is_file() { return Err(22); }
        readonly(&identity)
    }
    pub fn seek(descriptor: i32, offset: i64, whence: u8) -> Result<usize, i64> {
        if whence > 2 { return Err(22); }
        retry(|| unsafe { syscall(8, i64::from(descriptor), offset, i64::from(whence)) }).map(|n| n as usize)
    }
    pub fn modified(file: &std::fs::File) -> Result<usize, i64> {
        use std::os::unix::fs::MetadataExt;
        let stat = file.metadata().map_err(error)?;
        if !stat.is_file() { return Err(22); }
        let seconds = stat.mtime();
        let nanos = stat.mtime_nsec();
        if seconds < 0 || !(0..1_000_000_000).contains(&nanos) { return Err(75); }
        (seconds as usize).checked_mul(1_000_000_000)
            .and_then(|n| n.checked_add(nanos as usize)).ok_or(75)
    }
    pub fn open_storage(directory: &std::fs::File, bytes: &[u8], append: bool) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        let how = OpenHow {
            flags: if append { 0xa0442 } else { 0x800c2 },
            mode: 0o666,
            resolve: 0x0e,
        };
        let descriptor = retry(|| unsafe {
            syscall(437, i64::from(directory.as_raw_fd()), path.as_ptr(),
                &how as *const OpenHow, std::mem::size_of::<OpenHow>() as i64)
        })?;
        owned(descriptor)
    }

    pub fn open_private(directory: &std::fs::File, bytes: &[u8]) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        let how = OpenHow { flags: 0x800c2, mode: 0o600, resolve: 0x0e };
        owned(retry(|| unsafe {
            syscall(437, i64::from(directory.as_raw_fd()), path.as_ptr(),
                &how as *const OpenHow, std::mem::size_of::<OpenHow>() as i64)
        })?)
    }
    pub fn private_file(descriptor: i32) -> Result<(), i64> {
        if descriptor < 0 { return Err(9); }
        retry(|| unsafe { syscall(91, i64::from(descriptor), 0o600i64) }).map(|_| ())
    }
    pub fn random_bytes(bytes: &mut [u8]) -> Result<(), i64> {
        let mut offset = 0usize;
        while offset < bytes.len() {
            let count = retry(|| unsafe { syscall(318, bytes[offset..].as_mut_ptr(), bytes.len() - offset, 0i64) })? as usize;
            if count == 0 { return Err(5); }
            offset += count;
        }
        Ok(())
    }
    pub fn realtime_nanoseconds() -> Result<usize, i64> {
        let mut time = [0i64; 2];
        retry(|| unsafe { syscall(228, 0i64, time.as_mut_ptr()) })?;
        let seconds = usize::try_from(time[0]).map_err(|_| 75i64)?;
        let nanos = usize::try_from(time[1]).map_err(|_| 75i64)?;
        seconds.checked_mul(1_000_000_000).and_then(|value| value.checked_add(nanos)).ok_or(75)
    }
    pub fn realtime_seconds() -> Result<i64, i64> {
        let mut time = [0i64; 2];
        retry(|| unsafe { syscall(228, 0i64, time.as_mut_ptr()) })?;
        Ok(time[0])
    }
    pub fn stop_channel() -> Result<std::fs::File, i64> {
        let mask = 0x4000u64;
        let mut original = 0u64;
        retry(|| unsafe { syscall(14, 0i64, &mask as *const u64, &mut original as *mut u64, 8i64) })?;
        let descriptor = retry(|| unsafe { syscall(289, -1i64, &mask as *const u64, 8i64, 0x80800i64) });
        let result = descriptor.and_then(owned);
        if result.is_err() {
            let _ = retry(|| unsafe { syscall(14, 2i64, &original as *const u64, 0usize, 8i64) });
        } else {
            let original = if original & mask == 0 { 1u8 } else { 2u8 };
            let _ = STOP_MASK.compare_exchange(0, original, Ordering::SeqCst, Ordering::SeqCst);
        }
        result
    }
    pub fn consume_stop(descriptor: i32) -> Result<bool, i64> {
        let mut bytes = [0u8; 128];
        match read(descriptor, &mut bytes) {
            Err(11) => Ok(false),
            Err(error) => Err(error),
            Ok(128) if u32::from_ne_bytes(bytes[..4].try_into().unwrap()) == 15 => Ok(true),
            Ok(_) => Err(5),
        }
    }
    pub fn signal_target() -> Result<u32, i64> {
        Ok(retry(|| unsafe { syscall(39) })? as u32)
    }
    pub fn request_stop(pid: u32) -> Result<(), i64> {
        retry(|| unsafe { syscall(62, i64::from(pid), 15i64) }).map(|_| ())
    }

    pub fn sync_file(descriptor: i32) -> Result<(), i64> {
        if descriptor < 0 { return Err(9); }
        retry(|| unsafe { syscall(74, i64::from(descriptor)) }).map(|_| ())
    }

    pub fn truncate_file(descriptor: i32, length: usize) -> Result<(), i64> {
        if descriptor < 0 { return Err(9); }
        retry(|| unsafe { syscall(77, i64::from(descriptor), length as i64) }).map(|_| ())
    }

    pub fn lock_file_wait(descriptor: i32) -> Result<(), i64> {
        if descriptor < 0 { return Err(9); }
        retry(|| unsafe { syscall(73, i64::from(descriptor), 2i64) }).map(|_| ())
    }
    pub fn lock_file_exclusive(descriptor: i32) -> Result<(), i64> {
        if descriptor < 0 { return Err(9); }
        retry(|| unsafe { syscall(73, i64::from(descriptor), 6i64) }).map(|_| ())
    }

    pub fn read(descriptor: i32, bytes: &mut [u8]) -> Result<usize, i64> {
        retry(|| unsafe {
            syscall(
                0,
                i64::from(descriptor),
                bytes.as_mut_ptr(),
                bytes.len() as u64,
            )
        })
        .map(|count| count as usize)
    }

    pub fn write(descriptor: i32, bytes: &[u8]) -> Result<usize, i64> {
        retry(|| unsafe { syscall(1, i64::from(descriptor), bytes.as_ptr(), bytes.len() as u64) })
            .map(|count| count as usize)
    }

    pub fn read_to_end(descriptor: i32) -> Result<Vec<u8>, i64> {
        let mut bytes = Vec::new();
        let mut buffer = [0; 8192];
        loop {
            let count = read(descriptor, &mut buffer)?;
            if count == 0 {
                return Ok(bytes);
            }
            bytes.extend_from_slice(&buffer[..count]);
        }
    }

    pub fn write_all(descriptor: i32, mut bytes: &[u8]) -> Result<(), i64> {
        while !bytes.is_empty() {
            let count = write(descriptor, bytes)?;
            if count == 0 {
                return Err(5);
            }
            bytes = &bytes[count..];
        }
        Ok(())
    }
    pub fn error(error: std::io::Error) -> i64 {
        i64::from(error.raw_os_error().unwrap_or(5))
    }
    pub fn world_file(kind: u8) -> Result<Option<std::fs::File>, i64> {
        let descriptor = match kind {
            0 => retry(|| unsafe { syscall(319, c"velvalia".as_ptr(), 3_i64) }),
            1..=3 => retry(|| unsafe { syscall(72, i64::from(kind) - 1, 1030_i64, 3_i64) }),
            4 => retry(|| unsafe {
                syscall(
                    257,
                    -100_i64,
                    c"/proc/self/exe".as_ptr(),
                    0x80000_i64,
                    0_i64,
                )
            }),
            _ => return Err(22),
        };
        if matches!(kind, 1..=3) && descriptor == Err(9) {
            return Ok(None);
        }
        owned(descriptor?).map(Some)
    }
    pub fn rewind(descriptor: i32) -> Result<(), i64> {
        retry(|| unsafe { syscall(8, i64::from(descriptor), 0_i64, 0_i64) }).map(|_| ())
    }
    pub fn seal(descriptor: i32) -> Result<(), i64> {
        retry(|| unsafe { syscall(72, i64::from(descriptor), 1033_i64, 15_i64) }).map(|_| ())
    }
    pub fn executable(descriptor: i32) -> Result<(), i64> {
        retry(|| unsafe { syscall(91, i64::from(descriptor), 0o755_i64) }).map(|_| ())
    }
    pub fn create_readiness() -> Result<std::fs::File, i64> {
        owned(retry(|| unsafe { syscall(291, 0x80000_i64) })?)
    }
    pub fn set_nonblocking(descriptor: i32, enabled: bool) -> Result<(), i64> {
        let flags = retry(|| unsafe { syscall(72, i64::from(descriptor), 3_i64, 0_i64) })?;
        let flags = if enabled { flags | 2048 } else { flags & !2048 };
        retry(|| unsafe { syscall(72, i64::from(descriptor), 4_i64, flags) }).map(|_| ())
    }
    pub fn watch(readiness: i32, descriptor: i32, token: usize, interest: u8) -> Result<(), i64> {
        if interest > 3 { return Err(22); }
        let flags = u32::from(interest & 1) * 0x2001 | (u32::from(interest & 2) << 1);
        let mut event = [0u8; 12];
        event[..4].copy_from_slice(&flags.to_le_bytes());
        event[4..].copy_from_slice(&(token as u64).to_le_bytes());
        match retry(|| unsafe { syscall(233, i64::from(readiness), 1_i64, i64::from(descriptor), event.as_ptr()) }) {
            Ok(_) => Ok(()),
            Err(17) => retry(|| unsafe { syscall(233, i64::from(readiness), 3_i64, i64::from(descriptor), event.as_ptr()) }).map(|_| ()),
            Err(error) => Err(error),
        }
    }
    pub fn unwatch(readiness: i32, descriptor: i32) -> Result<(), i64> {
        retry(|| unsafe { syscall(233, i64::from(readiness), 2_i64, i64::from(descriptor), 0_i64) }).map(|_| ())
    }
    pub fn wait_events(readiness: i32, deadline_ns: usize) -> Result<Vec<(usize, u8)>, i64> {
        let mut events = [0u8; 64 * 12];
        loop {
            let mut clock = [0u8; 16];
            monotonic_time(&mut clock)?;
            let now = u64::from_le_bytes(clock[..8].try_into().unwrap()) * 1_000_000_000
                + u64::from_le_bytes(clock[8..].try_into().unwrap());
            let remaining = (deadline_ns as u64).saturating_sub(now);
            let timeout = [remaining / 1_000_000_000, remaining % 1_000_000_000];
            let count = unsafe { syscall(441, i64::from(readiness), events.as_mut_ptr(), 64_i64, timeout.as_ptr(), 0_i64, 8_i64) };
            if count < 0 {
                let error = i64::from(std::io::Error::last_os_error().raw_os_error().unwrap_or(5));
                if error == 4 { continue; }
                return Err(error);
            }
            let mut result = Vec::new();
            for event in events[..count as usize * 12].chunks_exact(12) {
                let kernel = u32::from_le_bytes(event[..4].try_into().unwrap());
                let token = u64::from_le_bytes(event[4..].try_into().unwrap()) as usize;
                let mut flags = 0u8;
                if kernel & 1 != 0 { flags |= 1; }
                if kernel & 4 != 0 { flags |= 2; }
                if kernel & 0x2010 != 0 { flags |= 4; }
                if kernel & 8 != 0 { flags |= 8; }
                result.push((token, flags));
            }
            return Ok(result);
        }
    }
    pub fn connect_deadline(address: &[u8], deadline: usize) -> Result<std::fs::File, i64> {
        fn now() -> Result<u64, i64> {
            let mut time = [0u8; 16];
            monotonic_time(&mut time)?;
            Ok(u64::from_le_bytes(time[..8].try_into().unwrap()) * 1_000_000_000
                + u64::from_le_bytes(time[8..].try_into().unwrap()))
        }
        if address.len() != 16 || address[0] != 2 || address[1] != 0 { return Err(22); }
        if now()? >= deadline as u64 { return Err(110); }
        let handle = owned(retry(|| unsafe { syscall(41, 2_i64, 0x80801_i64, 0_i64) })?)?;
        let status = unsafe { syscall(42, i64::from(handle.as_raw_fd()), address.as_ptr(), 16_i64) };
        if status < 0 {
            let error = i64::from(std::io::Error::last_os_error().raw_os_error().unwrap_or(5));
            if error != 106 {
                if !matches!(error, 4 | 114 | 115) { return Err(error); }
                let mut poll = [0u8; 8];
                poll[..4].copy_from_slice(&handle.as_raw_fd().to_le_bytes());
                poll[4..6].copy_from_slice(&4u16.to_le_bytes());
                loop {
                    let current = now()?;
                    if current >= deadline as u64 { return Err(110); }
                    let left = deadline as u64 - current;
                    let timeout = [(left / 1_000_000_000) as i64, (left % 1_000_000_000) as i64];
                    let count = unsafe { syscall(271, poll.as_mut_ptr(), 1_i64, timeout.as_ptr(), 0_i64, 8_i64) };
                    if count < 0 {
                        let error = i64::from(std::io::Error::last_os_error().raw_os_error().unwrap_or(5));
                        if error == 4 { continue; }
                        return Err(error);
                    }
                    if count == 0 { return Err(110); }
                    if u16::from_le_bytes(poll[6..].try_into().unwrap()) & 32 != 0 { return Err(9); }
                    let mut error = 0u32;
                    let mut size = 4u32;
                    retry(|| unsafe { syscall(55, i64::from(handle.as_raw_fd()), 1_i64, 4_i64,
                        &mut error as *mut u32, &mut size as *mut u32) })?;
                    if size != 4 { return Err(5); }
                    if error != 0 { return Err(i64::from(error)); }
                    break;
                }
            }
        }
        set_nonblocking(handle.as_raw_fd(), false)?;
        Ok(handle)
    }
    pub fn connect(address: &[u8]) -> Result<std::fs::File, i64> {

        if address.len() != 16 || address[0] != 2 || address[1] != 0 {
            return Err(22);
        }
        let handle = owned(retry(|| unsafe { syscall(41, 2_i64, 0x80001_i64, 0_i64) })?)?;
        match retry(|| unsafe { syscall(42, i64::from(handle.as_raw_fd()), address.as_ptr(), 16_i64) }) {
            Ok(_) | Err(106) => Ok(handle),
            Err(error) => Err(error),
        }
    }
    pub fn listen(address: &[u8]) -> Result<std::fs::File, i64> {
        if address.len() != 16 || address[0] != 2 || address[1] != 0 {
            return Err(22);
        }
        let handle = owned(retry(|| unsafe { syscall(41, 2_i64, 0x80001_i64, 0_i64) })?)?;
        let enabled = 1u32;
        retry(|| unsafe { syscall(54, i64::from(handle.as_raw_fd()), 1_i64, 2_i64, &enabled as *const u32, 4_i64) })?;
        retry(|| unsafe { syscall(49, i64::from(handle.as_raw_fd()), address.as_ptr(), 16_i64) })?;
        retry(|| unsafe { syscall(50, i64::from(handle.as_raw_fd()), i64::from(i32::MAX)) })?;
        Ok(handle)
    }
    pub fn accept(descriptor: i32) -> Result<std::fs::File, i64> {
        owned(retry(|| unsafe { syscall(288, i64::from(descriptor), 0_i64, 0_i64, 0x80000_i64) })?)
    }
    pub fn set_nodelay(descriptor: i32) -> Result<(), i64> {
        let enabled = 1u32;
        retry(|| unsafe { syscall(54, i64::from(descriptor), 6_i64, 1_i64, &enabled as *const u32, 4_i64) }).map(|_| ())
    }
    pub fn listener_address(descriptor: i32, address: &mut [u8]) -> Result<(), i64> {
        if address.len() != 16 { return Err(22); }
        let mut length = 16u32;
        retry(|| unsafe { syscall(51, i64::from(descriptor), address.as_mut_ptr(), &mut length as *mut u32) })?;
        if length != 16 { return Err(22); }
        Ok(())
    }
    pub fn monotonic_time(bytes: &mut [u8]) -> Result<(), i64> {
        if bytes.len() < 16 {
            return Err(22);
        }
        retry(|| unsafe { syscall(228, 1_i64, bytes.as_mut_ptr()) }).map(|_| ())
    }
    pub fn open_subdirectory(
        directory: &std::fs::File,
        bytes: &[u8],
    ) -> Result<std::fs::File, i64> {
        let path = path(bytes)?;
        let how = OpenHow {
            flags: 0x90000,
            mode: 0,
            resolve: 0x0e,
        };
        owned(retry(|| unsafe {
            syscall(
                437,
                i64::from(directory.as_raw_fd()),
                path.as_ptr(),
                &how as *const OpenHow,
                24_i64,
            )
        })?)
    }
    pub fn read_directory(descriptor: i32, bytes: &mut [u8]) -> Result<usize, i64> {
        retry(|| unsafe {
            syscall(
                217,
                i64::from(descriptor),
                bytes.as_mut_ptr(),
                bytes.len() as u64,
            )
        })
        .map(|n| n as usize)
    }
    fn name(bytes: &[u8]) -> Result<&CStr, i64> {
        let name = path(bytes)?;
        if name.to_bytes().is_empty()
            || name.to_bytes().contains(&b'/')
            || name.to_bytes() == b"."
            || name.to_bytes() == b".."
        {
            return Err(22);
        }
        Ok(name)
    }
    pub fn create_directory(directory: &std::fs::File, bytes: &[u8]) -> Result<(), i64> {
        let name = name(bytes)?;
        retry(|| unsafe {
            syscall(
                258,
                i64::from(directory.as_raw_fd()),
                name.as_ptr(),
                0o777_i64,
            )
        })
        .map(|_| ())
    }
    pub fn remove_entry(
        directory: &std::fs::File,
        bytes: &[u8],
        is_directory: bool,
    ) -> Result<(), i64> {
        let name = name(bytes)?;
        retry(|| unsafe {
            syscall(
                263,
                i64::from(directory.as_raw_fd()),
                name.as_ptr(),
                if is_directory { 0x200_i64 } else { 0 },
            )
        })
        .map(|_| ())
    }
    pub fn rename_entry(
        from: &std::fs::File,
        old: &[u8],
        to: &std::fs::File,
        new: &[u8],
    ) -> Result<(), i64> {
        let old = name(old)?;
        let new = name(new)?;
        retry(|| unsafe {
            syscall(
                264,
                i64::from(from.as_raw_fd()),
                old.as_ptr(),
                i64::from(to.as_raw_fd()),
                new.as_ptr(),
            )
        })
        .map(|_| ())
    }
    pub fn directory_identity(directory: &std::fs::File, bytes: &mut [u8]) -> Result<(), i64> {
        use std::os::unix::fs::MetadataExt;
        if bytes.len() != 16 { return Err(22); }
        let identity = directory.metadata().map_err(error)?;
        if !identity.is_dir() { return Err(22); }
        bytes[..8].copy_from_slice(&identity.dev().to_le_bytes());
        bytes[8..].copy_from_slice(&identity.ino().to_le_bytes());
        Ok(())
    }
    pub fn rename_new_entry(directory: &std::fs::File, old: &[u8], new: &[u8]) -> Result<(), i64> {
        let old = name(old)?;
        let new = name(new)?;
        retry(|| unsafe {
            syscall(316, i64::from(directory.as_raw_fd()), old.as_ptr(),
                i64::from(directory.as_raw_fd()), new.as_ptr(), 1_i64)
        }).map(|_| ())
    }
    pub fn open_regular_basename(directory: &std::fs::File, bytes: &[u8]) -> Result<std::fs::File, i64> {
        let name = name(bytes)?;
        // O_PATH | O_NOFOLLOW | O_CLOEXEC identifies special entries without data access.
        let identity = owned(retry(|| unsafe {
            syscall(257, i64::from(directory.as_raw_fd()), name.as_ptr(), 0x2a0000_i64, 0_i64)
        })?)?;
        if !identity.metadata().map_err(error)?.is_file() { return Err(22); }
        // Retain identity until the same inode has been reopened read-only.
        readonly(&identity)
    }
    pub fn readonly(file: &std::fs::File) -> Result<std::fs::File, i64> {
        let path = std::ffi::CString::new(std::format!("/proc/self/fd/{}", file.as_raw_fd())).unwrap();
        owned(retry(|| unsafe {
            syscall(257, -100_i64, path.as_ptr(), 0x80000_i64, 0_i64)
        })?)
    }
    pub fn duplicate(file: &std::fs::File) -> Result<std::fs::File, i64> {
        owned(retry(|| unsafe {
            syscall(72, i64::from(file.as_raw_fd()), 1030_i64, 4_i64)
        })?)
    }
    pub fn spawn_process(
        executable: &std::fs::File,
        arguments: &[u8],
        streams: [Option<&std::fs::File>; 4],
    ) -> Result<std::process::Child, i64> {
        use std::os::unix::ffi::OsStringExt;
        use std::os::unix::process::CommandExt;
        if arguments.is_empty() || arguments[arguments.len() - 1] != 0 {
            return Err(22);
        }
        let argv: Vec<std::ffi::OsString> = arguments[..arguments.len() - 1]
            .split(|byte| *byte == 0)
            .map(|value| std::ffi::OsString::from_vec(value.to_vec()))
            .collect();
        let executable = duplicate(executable)?;
        let result = streams[3].map(duplicate).transpose()?;
        let mut command =
            std::process::Command::new(std::format!("/proc/self/fd/{}", executable.as_raw_fd()));
        command.arg0(&argv[0]).args(&argv[1..]).env_clear();
        command.stdin(match streams[0] {
            Some(file) => std::process::Stdio::from(duplicate(file)?),
            None => std::process::Stdio::inherit(),
        });
        command.stdout(match streams[1] {
            Some(file) => std::process::Stdio::from(duplicate(file)?),
            None => std::process::Stdio::inherit(),
        });
        command.stderr(match streams[2] {
            Some(file) => std::process::Stdio::from(duplicate(file)?),
            None => std::process::Stdio::inherit(),
        });
        let strings: Vec<std::ffi::CString> = arguments[..arguments.len() - 1]
            .split(|byte| *byte == 0)
            .map(|value| std::ffi::CString::new(value).unwrap())
            .collect();
        let mut pointers: Vec<usize> = strings
            .iter()
            .map(|value| value.as_ptr() as usize)
            .collect();
        pointers.push(0);
        let stop_mask = STOP_MASK.load(Ordering::SeqCst);
        let executable_descriptor = executable.as_raw_fd();
        let result_descriptor = result.as_ref().map(|file| file.as_raw_fd());
        let mut closed = 0u8;
        for (index, stream) in streams.iter().enumerate() {
            if stream.is_none() {
                closed |= 1 << index;
            }
        }
        unsafe {
            command.pre_exec(move || {
                if stop_mask != 0 {
                    let mask = 0x4000u64;
                    let how = if stop_mask == 1 { 1i64 } else { 0i64 };
                    if syscall(14, how, &mask as *const u64, 0usize, 8i64) < 0 {
                        return Err(std::io::Error::last_os_error());
                    }
                }
                if syscall(157, 1_i64, 9_i64, 0_i64, 0_i64, 0_i64) < 0 {
                    return Err(std::io::Error::last_os_error());
                }
                for descriptor in 0..4 {
                    if closed & (1 << descriptor) != 0 {
                        syscall(3, descriptor as i64);
                    }
                }
                if let Some(result) = result_descriptor {
                    if syscall(33, i64::from(result), 3_i64) < 0 {
                        return Err(std::io::Error::last_os_error());
                    }
                }
                let _strings = &strings;
                syscall(
                    322,
                    i64::from(executable_descriptor),
                    c"".as_ptr(),
                    pointers.as_ptr(),
                    0usize,
                    0x1000_i64,
                );
                Err(std::io::Error::last_os_error())
            });
        }
        command.spawn().map_err(error)
    }
    pub fn wait_process(
        child: &mut std::process::Child,
        nonblocking: bool,
    ) -> Result<Option<i64>, i64> {
        use std::os::unix::process::ExitStatusExt;
        let status = if nonblocking {
            child.try_wait().map_err(error)?
        } else {
            Some(child.wait().map_err(error)?)
        };
        Ok(status.map(|value| i64::from(value.into_raw())))
    }
    pub fn process_status(status: i64) -> i64 {
        let signal = status & 127;
        if signal == 0 {
            (status >> 8) & 255
        } else {
            128 + signal
        }
    }
}
