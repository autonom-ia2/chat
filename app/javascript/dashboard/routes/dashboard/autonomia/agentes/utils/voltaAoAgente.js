// #4066 — quem sai do agente para trazer os seguros ou conectar o WhatsApp encontra "Voltar para {nome}" no fim da
// jornada. Fica na sessão da aba: as jornadas são de outras áreas, têm várias telas e passam pelo Facebook. Vale um passo
// por vez, por algumas horas, e acaba quando a pessoa abre o agente.
const CHAVE = 'agentes:voltaDoSeguro';
const VALE_POR = 3 * 60 * 60 * 1000;

// #4147: a marca no endereço das telas que também se abrem pelo menu (Adicionar canal, a tela do canal). Só quem tocou no
// botão do agente vê a volta ali.
export const DO_AGENTE = { de: 'agente' };

export const esquecerVolta = () => {
  try {
    window.sessionStorage.removeItem(CHAVE);
  } catch {
    // Aba sem armazenamento: não há volta guardada.
  }
};

// `passo`: FALTA.SEGUROS ou FALTA.CONECTAR (utils/seguroDoCliente).
export const guardarVolta = ({ conta, passo, id, nome }) => {
  try {
    window.sessionStorage.setItem(
      CHAVE,
      JSON.stringify({ conta: Number(conta), passo, id, nome, em: Date.now() })
    );
  } catch {
    // Aba sem armazenamento: o fim da jornada fica com os botões de sempre.
  }
};

export const lerVolta = ({ conta, passo }) => {
  try {
    const volta = JSON.parse(window.sessionStorage.getItem(CHAVE) || 'null');
    const vale =
      volta?.id &&
      volta.nome &&
      volta.passo === passo &&
      volta.conta === Number(conta) &&
      Date.now() - volta.em < VALE_POR;
    return vale ? { id: volta.id, nome: volta.nome } : null;
  } catch {
    return null;
  }
};
