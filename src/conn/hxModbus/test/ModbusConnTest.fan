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
using xeto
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

  @HxTestProj
  Void testOpen()
  {
    ext := addModbus

    // unreachable device fails the open, never reporting ok
    port := TcpListener().bind(IpAddr("127.0.0.1"), null)
    portNum := port.localPort
    port.close
    c := addConn(ext, portNum)
    c.ping.get
    verifyOpen(c, false)
    verifyEq(c.status, ConnStatus.down)
    verifyEq(c.state,  ConnState.closed)

    // reachable device which drops the socket fails the open on the read
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    try
    {
      c = addConn(ext, listener.localPort)
      f := c.ping
      listener.accept.close
      f.get
      verifyOpen(c, false)
      verifyEq(c.state, ConnState.closed)

      // the read failure names its cause
      err := proj.db.readById(c.id)["connErr"].toStr
      verify(err.startsWith("sys::IOErr: Low-level IO error: "), err)
    }
    finally listener.close
  }

  @HxTestProj
  Void testOpenGateway()
  {
    ext := addModbus
    verifyOpenGateway(ext, "modbus-rtutcp")
    verifyOpenGateway(ext, "modbus-tcp")
  }

  ** The gateway accepts, but the slave behind it never answers, so the
  ** open fails rather than report ok until the first ping times out
  private Void verifyOpenGateway(ConnExt ext, Str scheme)
  {
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    TcpSocket? s
    try
    {
      rec := addRec(["dis":"Modbus", "modbusConn":m,
                     "uri":`${scheme}://127.0.0.1:${listener.localPort}/`,
                     "modbusSlave":n(1), "modbusRegMapUri":`modbus.csv`,
                     "modbusReadTimeout":n(200, "ms")])
      proj.sync
      c := traced(ext.conn(rec.id))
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

  @HxTestProj
  Void testConnUpdated()
  {
    ext := addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    unit := AtomicInt(-1)
    serve(listener, unit)
    try
    {
      // watch a point so hxConn keeps the conn open
      c  := addConn(ext, listener.localPort)
      pt := addRec(["dis":"Ping", "point":m, "kind":"Number",
                    "modbusConnRef":c.id, "modbusCur":"ping"])
      proj.sync
      proj.watch.open("test").add(pt.id)
      syncConn(c)
      verifyEq(c.state, ConnState.open)
      c.ping.get
      verifyEq(unit.val, 1)

      // an edit closes the conn, and the reopen uses the new settings
      commit(proj.db.readById(c.id), ["modbusSlave":n(2)])
      syncConn(c)
      verifyEq(c.state, ConnState.closed)
      c.forceHouseKeeping.get
      syncConn(c)
      verifyEq(c.state, ConnState.open)
      c.ping.get
      verifyEq(unit.val, 2)

      // enabling reopens from the new rec before onConnUpdated,
      // which must leave that open conn alone
      commit(proj.db.readById(c.id), ["disabled":m])
      syncConn(c)
      verifyEq(c.state, ConnState.closed)
      commit(proj.db.readById(c.id), ["disabled":None.val])
      syncConn(c)
      verifyEq(c.state, ConnState.open)
    }
    finally listener.close
  }

//////////////////////////////////////////////////////////////////////////
// Sync Cur Err
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testSyncCurErr()
  {
    ext := addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    mute := AtomicBool(false)
    serve(listener, AtomicInt(-1), false, mute)
    try
    {
      rec := addRec(["dis":"Modbus", "modbusConn":m,
                     "uri":`modbus-tcp://127.0.0.1:${listener.localPort}/`,
                     "modbusSlave":n(1), "modbusRegMapUri":`modbus.csv`,
                     "modbusReadTimeout":n(200, "ms")])
      pt := addRec(["dis":"Ping", "point":m, "kind":"Number",
                    "modbusConnRef":rec.id, "modbusCur":"ping"])
      proj.sync
      c  := ext.conn(rec.id)
      cp := ext.point(pt.id)
      c.syncCur([cp]).get
      verifyEq(cp->curState->status, ConnStatus.ok)

      // a failed read fails its points, so a reopen through a gateway that
      // accepts while the device is silent can't report the last value as ok
      mute.val = true
      c.syncCur([cp]).get
      verifyEq(c.state, ConnState.closed)
      verifyNotEq(cp->curState->status, ConnStatus.ok)
      verifyNull(cp->curState->val)
    }
    finally listener.close
  }

//////////////////////////////////////////////////////////////////////////
// Ext Restart
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testExtRestart()
  {
    addExt("hx.platform.serial")
    ext := addModbus
    rec := addRec(["dis":"RTU", "modbusConn":m, "uri":`modbus-rtu://test-9600-8n1-none`,
                   "modbusSlave":n(1), "modbusRegMapUri":`modbus.csv`,
                   "modbusReadTimeout":n(100, "ms")])
    proj.sync
    verifySilentRtu(ext.conn(rec.id))

    // a restarted ext opens the serial port as itself, not as the ext it
    // replaced, whose rec is gone
    proj.libs.remove("hx.modbus")
    proj.sync
    ext = addModbus
    verifySilentRtu(ext.conn(rec.id))
  }

  ** The test port never answers, so the open gets as far as the slave:
  ** the port opened, but the open fails rather than report ok
  private Void verifySilentRtu(Conn c)
  {
    traced(c).ping.get
    verifyOpen(c, false)
    verifyEq(proj.db.readById(c.id)["connErr"], "hxModbus::ModbusTimeoutErr: Response timeout after 100ms")
  }

//////////////////////////////////////////////////////////////////////////
// Busy Link
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testCloseBusyLink()
  {
    ext := (ModbusExt)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    TcpSocket? s
    try
    {
      // a device which never answers keeps the link busy
      uri := `modbus-tcp://127.0.0.1:${listener.localPort}/`
      p   := proj
      dev := ModbusDev
      {
        it.rec          = Etc.dict0
        it.proj         = p
        it.uri          = uri
        it.slave        = 1
        it.regMap       = ModbusRegMap.fromFile(p.dir + `modbus.csv`)
        it.frameDelay   = 0sec
        it.readTimeout  = 10sec
        it.timeout      = 10sec
        it.log          = ext.log
      }
      link := ext.links.get(uri)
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

  @HxTestProj
  Void testEchoMismatch()
  {
    ext := (ModbusExt)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    serve(listener, AtomicInt(-1), true)
    try
    {
      // a write the device echoes back wrong fails only the write
      c := addConn(ext, listener.localPort)
      verifyErrMsg(ModbusEchoErr#, "Address mismatch 1 != 2") { ext.write(c.id, "sp", n(5)) }
      verifyEq(c.state, ConnState.open)

      // the whole response was read, so the next request is still in sync
      verifyEq(ext.read(c.id, ["ping"]).first->val, n(0))
      verifyEq(c.state, ConnState.open)
    }
    finally listener.close
  }

//////////////////////////////////////////////////////////////////////////
// Gateway Err
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testGatewayErr()
  {
    ext := (ModbusExt)addModbus
    listener := TcpListener().bind(IpAddr("127.0.0.1"), null)
    exc := AtomicInt(0)
    accepts := AtomicInt(0)
    serve(listener, AtomicInt(-1), false, AtomicBool(false), exc, accepts)
    try
    {
      // two slaves behind one gateway share its socket
      c1 := addConn(ext, listener.localPort, 1)
      c2 := addConn(ext, listener.localPort, 2)
      verifyEq(ext.read(c1.id, ["ping"]).first->val, n(0))
      verifyEq(ext.read(c2.id, ["ping"]).first->val, n(0))

      // slave 2 is gone: a write fails its conn as down, not just the write
      exc.val = 10
      verifyErrMsg(DownErr#, "Exception code 10: Gateway Path Unavailable [slave=2]") { ext.write(c2.id, "sp", n(5)) }
      verifyEq(c2.state,  ConnState.closed)
      verifyEq(c2.status, ConnStatus.down)

      // the reopen fails on the ping
      verifyErr(NotOpenLibErr#) { ext.read(c2.id, ["ping"]) }
      verifyEq(c2.status, ConnStatus.down)

      // a poll fails the conn as down, and its points with it
      exc.val = 0
      verifyEq(ext.read(c2.id, ["ping"]).first->val, n(0))
      pt := addRec(["dis":"Ping", "point":m, "kind":"Number",
                    "modbusConnRef":c2.id, "modbusCur":"ping"])
      proj.sync
      exc.val = 11
      c2.syncCur([ext.point(pt.id)]).get
      verifyEq(c2.state,  ConnState.closed)
      verifyEq(c2.status, ConnStatus.down)
      proj.sync
      verifyEq(proj.db.readById(pt.id)->curStatus, "down")
      verifyEq(proj.db.readById(c2.id)->connErr, "Exception code 11: Gateway Target Device Failed to Respond [slave=2]")

      // slave 1 never noticed, and the socket was never recycled
      verifyEq(ext.read(c1.id, ["ping"]).first->val, n(0))
      verifyEq(c1.state, ConnState.open)
      verifyEq(accepts.val, 1)
    }
    finally listener.close
  }

  ** Answer every read on listener with zeros, recording the unit id. Echo
  ** single writes, off by one address if badEcho. Answer nothing while mute.
  ** Answer every request to unit 2 with exception code exc if it is
  ** non-zero. Count the sockets accepted in accepts.
  private Void serve(TcpListener listener, AtomicInt unit, Bool badEcho := false, AtomicBool mute := AtomicBool(false),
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
            if (mute.val) continue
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

  private ConnExt addModbus()
  {
    ext := (ConnExt)addExt("hx.modbus")
    (proj.dir + `modbus.csv`).out.print(
      Str<|name,addr,data,rw
           ping,40001,u2,r
           sp,40002,u2,rw|>).flush.close
    return ext
  }

  private Void syncConn(Conn c)
  {
    proj.sync
    c.sendSync(HxMsg("sync"))
  }

  private Conn addConn(ConnExt ext, Int port, Int slave := 1)
  {
    rec := addRec(["dis":"Modbus", "modbusConn":m,
                   "uri":`modbus-tcp://127.0.0.1:${port}/`,
                   "modbusSlave":n(slave), "modbusRegMapUri":`modbus.csv`])
    proj.sync
    return traced(ext.conn(rec.id))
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
