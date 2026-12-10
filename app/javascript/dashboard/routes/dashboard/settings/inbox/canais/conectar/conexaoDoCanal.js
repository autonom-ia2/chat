// #3651 — o que falta para o canal atender, do jeito que "Quem atende" e "Pronto" precisam dizer: 'conectado', 'falta-qr'
// (ler o QR Code resolve) ou 'parada' (número bloqueado pelo WhatsApp ou conserto do nosso lado: o QR Code não resolve, e
// a tela da conexão explica).
import { ESTADOS, estadoDoCanal } from '../estadoDoCanal';

const COM_QR_CODE = [ESTADOS.NUNCA_CONECTOU, ESTADOS.CAIU];

export const conexaoDoCanal = caixa => {
  const estado = estadoDoCanal(caixa);
  if (estado === ESTADOS.FUNCIONANDO) return 'conectado';
  return COM_QR_CODE.includes(estado) ? 'falta-qr' : 'parada';
};
