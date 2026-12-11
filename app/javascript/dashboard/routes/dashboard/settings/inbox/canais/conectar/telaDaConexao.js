// #3669 — Em que tela a conexão pelo QR Code está, a partir do estado da conexão (useConexaoPorQr). Fica fora do
// componente para a moldura (o título da jornada) e o miolo (ConexaoPorQr) lerem a mesma resposta, na mesma hora.
export const telaDaConexao = ({
  lostAccess,
  connected,
  wrongPhone,
  ban,
  status,
  otherPerson,
  problem,
  isExpired,
  isStopped,
  isBlocked,
  noAnswer,
  isShowingCode,
  isQrLate,
  canUseCode,
  stuckAlone,
  qrDataUrl,
  isFinishing,
}) => {
  if (lostAccess.value) return 'sem-acesso';
  if (connected.value) return wrongPhone.value ? 'outro-numero' : 'conectou';
  if (ban.value) return 'bloqueado';
  if (status.value === 'engine_issue') return 'nosso-lado';
  if (status.value === 'preparing') return 'preparando';
  if (otherPerson.value !== null) return 'outra-pessoa';
  if (problem.value === 'engine') return 'sistema-fora';
  if (problem.value === 'failed') return 'nao-deu';
  if (isExpired.value && wrongPhone.value) return 'celular-errado';
  if (isExpired.value) return isStopped.value ? 'nao-conectado' : 'venceu';
  if (isBlocked.value) return 'preso';
  if (noAnswer.value) return 'sem-resposta';
  if (isShowingCode.value && status.value === 'awaiting_scan') return 'codigo';
  if (
    (isQrLate.value && canUseCode.value) ||
    (stuckAlone.value && !canUseCode.value)
  )
    return 'qr-demorando';
  if (!qrDataUrl.value || isFinishing.value) return 'esperando';
  return 'qr';
};
