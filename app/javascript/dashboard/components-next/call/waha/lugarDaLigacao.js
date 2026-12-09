// #3530 — o lugar do cartão da ligação dentro da conversa aberta, acima da caixa de escrever. A conversa
// (LugarDaLigacaoNaConversa, no MessagesView) põe aqui o elemento dela ao montar e tira ao desmontar; a
// JanelaDaLigacaoWaha leva para lá, com Teleport, o cartão da ligação desta conversa, que assim não fica por cima das
// mensagens. Sem conversa aberta, o cartão segue flutuando no canto.
import { shallowRef } from 'vue';

export const lugarNaConversa = shallowRef(null);
