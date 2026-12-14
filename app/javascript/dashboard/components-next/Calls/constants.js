import {
  VOICE_CALL_STATUS,
  VOICE_CALL_DIRECTION,
} from 'dashboard/components-next/message/constants';

// O `provider` das ligações da caixa WAHA (o mesmo de stores/ligacoesWaha).
const PROVEDOR_WAHA = 'waha';

export const CALL_KIND = {
  ONGOING: 'ongoing',
  INCOMING: 'incoming',
  OUTGOING: 'outgoing',
  MISSED: 'missed',
  NO_REPLY: 'no_reply',
  FAILED: 'failed',
};

// The API returns display values: status (ringing/in-progress/completed/
// no-answer/failed) and direction (inbound/outbound). The list UI presents
// them as a single "kind" per row.
export const getCallKind = call => {
  if (
    [VOICE_CALL_STATUS.RINGING, VOICE_CALL_STATUS.IN_PROGRESS].includes(
      call.status
    )
  ) {
    return CALL_KIND.ONGOING;
  }
  const isInbound = call.direction === VOICE_CALL_DIRECTION.INBOUND;
  // A ligação feita pela caixa WAHA que o cliente recusou não é falha: ele não atendeu (#3509). Twilio e WhatsApp
  // Cloud seguem como antes.
  if (
    call.provider === PROVEDOR_WAHA &&
    call.status === VOICE_CALL_STATUS.REJECTED &&
    !isInbound
  ) {
    return CALL_KIND.NO_REPLY;
  }
  if (
    [VOICE_CALL_STATUS.FAILED, VOICE_CALL_STATUS.REJECTED].includes(call.status)
  ) {
    return CALL_KIND.FAILED;
  }
  if (call.status === VOICE_CALL_STATUS.NO_ANSWER) {
    return isInbound ? CALL_KIND.MISSED : CALL_KIND.NO_REPLY;
  }
  return isInbound ? CALL_KIND.INCOMING : CALL_KIND.OUTGOING;
};

// Filter chips map to the status/direction params supported by CallFinder.
export const CALL_ACTIVITY_PARAMS = {
  missed: {
    status: VOICE_CALL_STATUS.NO_ANSWER,
    direction: VOICE_CALL_DIRECTION.INBOUND,
  },
  no_reply: {
    status: VOICE_CALL_STATUS.NO_ANSWER,
    direction: VOICE_CALL_DIRECTION.OUTBOUND,
  },
  incoming: { direction: VOICE_CALL_DIRECTION.INBOUND },
  outgoing: { direction: VOICE_CALL_DIRECTION.OUTBOUND },
  in_progress: { status: VOICE_CALL_STATUS.IN_PROGRESS },
  // #3606 (P4): atendidas pela agente de IA (CallFinder#filter_by_agente_ia).
  agente_ia: { agente_ia: true },
};
