// #3911 — os canais que a pessoa mandou desfazer ("Não é este perfil?") e o servidor ainda está apagando, por número do
// canal. Fica fora das telas de propósito: o canal some da loja no meio da espera (o aviso do servidor atualiza a lista),
// e a tela pode ser trocada ou guardada. Enquanto o canal está aqui, Quem atende mostra a espera (`DesfazendoInstagram`) e
// não deixa apagar de novo nem salvar a equipe.
import { reactive } from 'vue';

const saindo = reactive({});

export const canalSaindo = id => saindo[id] || null;
// O pedido de apagar foi aceito. A caixa vai copiada: a da loja vai sumir.
export const marcarCanalSaindo = caixa => {
  saindo[caixa.id] = { caixa: { ...caixa }, desde: Date.now(), saiu: false };
};
export const marcarQueSaiu = id => {
  if (saindo[id]) saindo[id].saiu = true;
};
export const esquecerCanalSaindo = id => {
  delete saindo[id];
};
