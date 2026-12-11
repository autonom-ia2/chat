// #3651 — o que falta para o canal atender, do jeito que "Quem atende" e "Pronto" precisam dizer: 'conectado', 'falta-qr'
// (ler o QR Code resolve), 'bloqueado' (o WhatsApp bloqueou o número) ou 'parada' (conserto do nosso lado). Nos dois
// últimos o QR Code não resolve, e a tela da conexão explica.
import { ESTADOS, estadoDoCanal } from '../estadoDoCanal';

const COM_QR_CODE = [ESTADOS.NUNCA_CONECTOU, ESTADOS.CAIU];

export const conexaoDoCanal = caixa => {
  const estado = estadoDoCanal(caixa);
  if (estado === ESTADOS.FUNCIONANDO) return 'conectado';
  if (COM_QR_CODE.includes(estado)) return 'falta-qr';
  return estado === ESTADOS.BLOQUEADO ? 'bloqueado' : 'parada';
};
