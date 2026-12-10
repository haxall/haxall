//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   12 Nov 2026  Matthew Giannini  Creation
//

using concurrent
using inet
using haystack
using hx
using hxConn

**
** ModbusConnTest
**
class ModbusConnTest : HxTest
{

//////////////////////////////////////////////////////////////////////////
// Open
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testOpen()
  {
    lib := addModbus

    // unreachable device fails the open, never reporting ok
    port := TcpListener().bind(IpAddr("127.0.0.1"), null)
    portNum := port.localPort
    port.close
    c := addConn(lib, portNum)
    c.ping.get
    verifyOpen(c, false)
    verifyEq(c.status, ConnStatus.down)
    verifyEq(c.state,  ConnState.closed)

    // reachable device which drops the socket fails the open on the read
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    try
    {
      c = addConn(lib, listener.localPort)
      f := c.ping
      listener.accept.close
      f.get
      verifyOpen(c, false)
      verifyEq(c.state, ConnState.closed)

      // the read failure names its cause
      err := rt.db.readById(c.id)["connErr"].toStr
      verify(err.startsWith("sys::IOErr: Low-level IO error: "), err)
    }
    finally listener.close
  }

  @HxRuntimeTest
  Void testOpenGateway()
  {
    lib := addModbus
    verifyOpenGateway(lib, "modbus-rtutcp")
    verifyOpenGateway(lib, "modbus-tcp")
  }

  ** The gateway accepts, but the slave behind it never answers, so the
  ** open fails rather than report ok until the first ping times out
  private Void verifyOpenGateway(ConnLib lib, Str scheme)
  {
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    TcpSocket? s
    try
    {
      rec := addRec(["dis":"Modbus", "modbusConn":m,
                     "uri":`${scheme}://127.0.0.1:${listener.localPort}/`,
                     "modbusSlave":n(1), "modbusRegMapUri":`modbus.csv`,
                     "modbusReadTimeout":n(200, "ms")])
      rt.sync
      c := traced(lib.conn(rec.id))
      f := c.ping
      s = listener.accept
      f.get
      verifyOpen(c, false)
      verifyEq(c.status, ConnStatus.down)
      verifyEq(c.state,  ConnState.closed)
    }
    finally { s?.close; listener.close }
  }

//////////////////////////////////////////////////////////////////////////
// Conn Updated
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testConnUpdated()
  {
    lib := addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    unit := AtomicInt(-1)
    serve(listener, unit)
    try
    {
      // watch a point so hxConn keeps the conn open
      c  := addConn(lib, listener.localPort)
      pt := addRec(["dis":"Ping", "point":m, "kind":"Number",
                    "modbusConnRef":c.id, "modbusCur":"ping"])
      rt.sync
      rt.watch.open("test").add(pt.id)
      syncConn(c)
      verifyEq(c.state, ConnState.open)
      c.ping.get
      verifyEq(unit.val, 1)

      // an edit closes the conn, and the reopen uses the new settings
      commit(rt.db.readById(c.id), ["modbusSlave":n(2)])
      syncConn(c)
      verifyEq(c.state, ConnState.closed)
      c.forceHouseKeeping.get
      syncConn(c)
      verifyEq(c.state, ConnState.open)
      c.ping.get
      verifyEq(unit.val, 2)

      // enabling reopens from the new rec before onConnUpdated,
      // which must leave that open conn alone
      commit(rt.db.readById(c.id), ["disabled":m])
      syncConn(c)
      verifyEq(c.state, ConnState.closed)
      commit(rt.db.readById(c.id), ["disabled":Remove.val])
      syncConn(c)
      verifyEq(c.state, ConnState.open)
    }
    finally listener.close
  }

//////////////////////////////////////////////////////////////////////////
// Lib Restart
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testLibRestart()
  {
    addLib("platformSerial")
    lib := addModbus
    rec := addRec(["dis":"RTU", "modbusConn":m, "uri":`modbus-rtu://test-9600-8n1-none`,
                   "modbusSlave":n(1), "modbusRegMapUri":`modbus.csv`,
                   "modbusReadTimeout":n(100, "ms")])
    rt.sync
    verifySilentRtu(lib.conn(rec.id))

    // a restarted lib opens the serial port as itself, not as the lib it
    // replaced, whose rec is gone
    rt.libs.remove("modbus")
    rt.sync
    lib = addModbus
    verifySilentRtu(lib.conn(rec.id))
  }

  ** The test port never answers, so the open gets as far as the slave:
  ** the port opened, but the open fails rather than report ok
  private Void verifySilentRtu(Conn c)
  {
    traced(c).ping.get
    verifyOpen(c, false)
    verifyEq(rt.db.readById(c.id)["connErr"], "hxModbus::ModbusTimeoutErr: Response timeout after 100ms")
  }

//////////////////////////////////////////////////////////////////////////
// Busy Link
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testCloseBusyLink()
  {
    lib := (ModbusLib)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    TcpSocket? s
    try
    {
      // a device which never answers keeps the link busy
      uri := `modbus-tcp://127.0.0.1:${listener.localPort}/`
      dev := ModbusDev
      {
        it.rec          = Etc.emptyDict
        it.uri          = uri
        it.slave        = 1
        it.regMap       = ModbusRegMap.fromFile(rt.dir + `modbus.csv`)
        it.frameDelay   = 0sec
        it.readTimeout  = 10sec
        it.timeout      = 10sec
        it.log          = lib.log
      }
      link := lib.links.get(uri)
      Actor(ActorPool()) |->| { link.ping(dev) }.send(null)
      s = listener.accept

      // close gives up waiting rather than hold the conn in closing
      t1 := Duration.now
      link.close(200ms)
      verify(Duration.now - t1 < 2sec)
    }
    finally { s?.close; listener.close }
  }

//////////////////////////////////////////////////////////////////////////
// Echo Mismatch
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testEchoMismatch()
  {
    lib := (ModbusLib)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    serve(listener, AtomicInt(-1), true)
    try
    {
      // a write the device echoes back wrong fails only the write
      c := addConn(lib, listener.localPort)
      verifyErrMsg(ModbusEchoErr#, "Address mismatch 1 != 2") { lib.write(c.id, "sp", n(5)) }
      verifyEq(c.state, ConnState.open)

      // the whole response was read, so the next request is still in sync
      verifyEq(lib.read(c.id, ["ping"]).first->val, n(0))
      verifyEq(c.state, ConnState.open)
    }
    finally listener.close
  }

//////////////////////////////////////////////////////////////////////////
// Gateway Err
//////////////////////////////////////////////////////////////////////////

  @HxRuntimeTest
  Void testGatewayErr()
  {
    lib := (ModbusLib)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    exc := AtomicInt(0)
    accepts := AtomicInt(0)
    serve(listener, AtomicInt(-1), false, exc, accepts)
    try
    {
      // two slaves behind one gateway share its socket
      c1 := addConn(lib, listener.localPort, 1)
      c2 := addConn(lib, listener.localPort, 2)
      verifyEq(lib.read(c1.id, ["ping"]).first->val, n(0))
      verifyEq(lib.read(c2.id, ["ping"]).first->val, n(0))

      // slave 2 is gone: a write fails its conn as down, not just the write
      exc.val = 10
      verifyErrMsg(DownErr#, "Exception code 10: Gateway Path Unavailable [slave=2]") { lib.write(c2.id, "sp", n(5)) }
      verifyEq(c2.state,  ConnState.closed)
      verifyEq(c2.status, ConnStatus.down)

      // the reopen fails on the ping
      verifyErr(NotOpenLibErr#) { lib.read(c2.id, ["ping"]) }
      verifyEq(c2.status, ConnStatus.down)

      // a poll fails the conn as down, and its points with it
      exc.val = 0
      verifyEq(lib.read(c2.id, ["ping"]).first->val, n(0))
      pt := addRec(["dis":"Ping", "point":m, "kind":"Number",
                    "modbusConnRef":c2.id, "modbusCur":"ping"])
      rt.sync
      exc.val = 11
      c2.syncCur([lib.point(pt.id)]).get
      verifyEq(c2.state,  ConnState.closed)
      verifyEq(c2.status, ConnStatus.down)
      rt.sync
      verifyEq(rt.db.readById(pt.id)->curStatus, "down")
      verifyEq(rt.db.readById(c2.id)->connErr, "Exception code 11: Gateway Target Device Failed to Respond [slave=2]")

      // slave 1 never noticed, and the socket was never recycled
      verifyEq(lib.read(c1.id, ["ping"]).first->val, n(0))
      verifyEq(c1.state, ConnState.open)
      verifyEq(accepts.val, 1)
    }
    finally listener.close
  }

  ** Answer every read on listener with zeros, recording the unit id. Echo
  ** single writes, off by one address if badEcho. Answer every request to
  ** unit 2 with exception code exc if it is non-zero. Count the sockets
  ** accepted in accepts.
  private Void serve(TcpListener listener, AtomicInt unit, Bool badEcho := false,
                     AtomicInt exc := AtomicInt(0), AtomicInt accepts := AtomicInt(0))
  {
    Actor(ActorPool()) |Unsafe msg->Obj?|
    {
      TcpListener l := msg.val
      while (true)
      {
        TcpSocket? s
        try s = l.accept
        catch (Err e) return null
        accepts.increment
        try
        {
          while (true)
          {
            req := s.in.readBufFully(null, 12)
            tx  := req.readU2
            req.readU2; req.readU2
            unit.val = req.read
            fc  := req.read
            addr  := req.readU2
            count := req.readU2
            out := s.out
            if (unit.val == 2 && exc.val != 0)
            {
              out.writeI2(tx).writeI2(0).writeI2(3)
              out.write(unit.val).write(fc.or(0x80)).write(exc.val)
            }
            else if (fc == 0x05 || fc == 0x06)
            {
              out.writeI2(tx).writeI2(0).writeI2(6)
              out.write(unit.val).write(fc).writeI2(badEcho ? addr + 1 : addr).writeI2(count)
            }
            else
            {
              out.writeI2(tx).writeI2(0).writeI2(3 + count * 2)
              out.write(unit.val).write(fc).write(count * 2)
              count.times { out.writeI2(0) }
            }
            out.flush
          }
        }
        catch (IOErr e) {}
        finally s.close
      }
      return null
    }.send(Unsafe(listener))
  }

//////////////////////////////////////////////////////////////////////////
// Support
//////////////////////////////////////////////////////////////////////////

  private ConnLib addModbus()
  {
    lib := (ConnLib)addLib("modbus")
    (rt.dir + `modbus.csv`).out.print(
      Str<|name,addr,data,rw
           ping,40001,u2,r
           sp,40002,u2,rw|>).flush.close
    return lib
  }

  private Void syncConn(Conn c)
  {
    rt.sync
    c.sendSync(HxMsg("sync"))
  }

  private Conn addConn(ConnLib lib, Int port, Int slave := 1)
  {
    rec := addRec(["dis":"Modbus", "modbusConn":m,
                   "uri":`modbus-tcp://127.0.0.1:${port}/`,
                   "modbusSlave":n(slave), "modbusRegMapUri":`modbus.csv`])
    rt.sync
    return traced(lib.conn(rec.id))
  }

  private Conn traced(Conn c)
  {
    c.trace.enable
    return c
  }

  private Void verifyOpen(Conn c, Bool ok)
  {
    phases := c.trace.read.findAll |x| { x.type == "phase" }.map |x->Str| { x.msg }
    verifyEq(phases.contains("open ok"),  ok)
    verifyEq(phases.contains("open err"), !ok)
  }
}
