// #3911 — os canais que a pessoa mandou desfazer ("Não é este perfil?") e o servidor ainda está apagando, por número do
// canal. Fica fora das telas de propósito: o canal some da loja no meio da espera (o aviso do servidor atualiza a lista),
// e a tela pode ser trocada, guardada ou recarregada (por isso também fica na sessão da aba). Enquanto o canal está aqui,
// Quem atende mostra a espera (`DesfazendoInstagram`) e não deixa apagar de novo nem salvar a equipe.
import { reactive, watch } from 'vue';

const CHAVE = 'conectarInstagram:saindo';
const guardados = () => {
  try {
    return JSON.parse(window.sessionStorage.getItem(CHAVE) || '{}');
  } catch {
    return {};
  }
};
const saindo = reactive(guardados());
watch(
  saindo,
  agora => {
    try {
      window.sessionStorage.setItem(CHAVE, JSON.stringify(agora));
    } catch {
      // Aba sem armazenamento: só o recarregar perde a espera.
    }
  },
  { flush: 'sync' }
);

export const canalSaindo = id => saindo[id] || null;
// O pedido de apagar foi aceito. Vai só o que a espera mostra: a caixa da loja vai sumir.
export const marcarCanalSaindo = caixa => {
  const { id, name, provider_name, channel_type } = caixa;
  saindo[id] = {
    caixa: { id, name, provider_name, channel_type },
    desde: Date.now(),
    saiu: false,
  };
};
export const marcarQueSaiu = id => {
  if (saindo[id]) saindo[id].saiu = true;
};
export const esquecerCanalSaindo = id => {
  delete saindo[id];
};

// O pedido em andamento no canal, 'salvando' a equipe, 'abrindo' o Pronto ou 'desfazendo', por número do canal. O painel guarda cópias da
// mesma tela (keep-alive): quem pede para desfazer, volta e avança pode cair em outra cópia, e ela não pode salvar a
// equipe de um canal que está sendo apagado, nem o contrário. Só na memória: recarregar a página zera.
const pedidos = reactive({});
export const pedidoNoCanal = id => pedidos[id] || '';
export const ocuparCanal = (id, pedido) => {
  pedidos[id] = pedido;
};
export const liberarCanal = id => {
  delete pedidos[id];
};
