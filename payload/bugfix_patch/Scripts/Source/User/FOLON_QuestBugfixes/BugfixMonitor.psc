Scriptname FOLON_QuestBugfixes:BugfixMonitor extends Quest

Int gw107Ticks = 0
Int mq105Ticks = 0
Bool initialized = false

Event OnInit()
    self.StartWatchdog()
EndEvent

Event OnQuestInit()
    self.StartWatchdog()
EndEvent

Function StartWatchdog()
    If !initialized
        initialized = true
        Actor pRef = Game.GetPlayer()
        ScriptObject pObj = pRef as ScriptObject
        self.RegisterForRemoteEvent(pObj, "OnPlayerLoadGame")
    EndIf
    self.CheckAndFix()
    self.StartTimer(4.0, 1)
EndFunction

Event Actor.OnPlayerLoadGame(Actor akSender)
    self.CheckAndFix()
    self.StartTimer(4.0, 1)
EndEvent

Event OnTimer(Int aiTimerID)
    self.CheckAndFix()
    self.StartTimer(4.0, 1)
EndEvent

Function CheckAndFix()
    ; ------------------------------------------------------------------
    ; Fix 1: Folon_GW101 ("Swan & Mitre") Stage 107 / InsideSMScene stall
    ; ------------------------------------------------------------------
    Form gwForm = Game.GetFormFromFile(0x001C76B4, "LondonWorldSpace.esm")
    If gwForm != None
        Quest gw101 = gwForm as Quest
        Form scForm = Game.GetFormFromFile(0x002AE92D, "LondonWorldSpace.esm")
        Scene smScene = scForm as Scene
        Bool done110 = gw101.GetStageDone(110)
        Bool done220 = gw101.GetStageDone(220)
        If done110 && !done220
            If smScene != None
                Bool playing = smScene.IsPlaying()
                If playing
                    smScene.Stop()
                    ReferenceAlias nelsonAl = gw101.GetAlias(8) as ReferenceAlias
                    If nelsonAl != None
                        Actor nelsonAct = nelsonAl.GetActorRef()
                        If nelsonAct != None
                            nelsonAct.EvaluatePackage(false)
                        EndIf
                    EndIf
                    ReferenceAlias winstonAl = gw101.GetAlias(3) as ReferenceAlias
                    If winstonAl != None
                        Actor winstonAct = winstonAl.GetActorRef()
                        If winstonAct != None
                            winstonAct.EvaluatePackage(false)
                        EndIf
                    EndIf
                EndIf
            EndIf
            gw107Ticks = 0
        Else
            Bool done107 = gw101.GetStageDone(107)
            If done107 && !done110
                gw107Ticks += 1
                Bool sceneDead = false
                If smScene != None
                    If !smScene.IsPlaying()
                        sceneDead = true
                    EndIf
                EndIf
                If sceneDead || gw107Ticks >= 5
                    If smScene != None
                        smScene.Stop()
                    EndIf
                    gw101.SetStage(110)
                    gw107Ticks = 0
                EndIf
            Else
                gw107Ticks = 0
            EndIf
        EndIf
    EndIf

    ; ------------------------------------------------------------------
    ; Fix 2: Folon_MQ105 ("Fidei Defensor") Escape trigger fail (55/58->59/60)
    ; ------------------------------------------------------------------
    Form mqForm = Game.GetFormFromFile(0x0019FC81, "LondonWorldSpace.esm")
    If mqForm != None
        Quest mq105 = mqForm as Quest
        Bool running = mq105.IsRunning()
        Int curStg = mq105.GetStage()
        Bool done59 = mq105.GetStageDone(59)
        If running && !done59 && (curStg == 55 || curStg == 58)
            Actor pAct = Game.GetPlayer()
            ObjectReference pObj = pAct as ObjectReference
            Bool inInt = pObj.IsInInterior()
            Form cForm = Game.GetFormFromFile(0x00118E33, "LondonWorldSpace.esm")
            Cell guildCell = cForm as Cell
            Cell curCell = pObj.GetParentCell()
            If !inInt && curCell != guildCell
                mq105Ticks += 1
                If mq105Ticks >= 2
                    mq105.SetStage(59)
                    mq105.SetStage(60)
                    mq105Ticks = 0
                EndIf
            Else
                mq105Ticks = 0
            EndIf
        Else
            mq105Ticks = 0
        EndIf
    EndIf
EndFunction
