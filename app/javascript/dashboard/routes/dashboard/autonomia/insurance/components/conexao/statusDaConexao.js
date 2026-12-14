import { ref } from 'vue';

// #3719 PR 3c — o último status da conexão com o Aggilizador que o servidor mandou, ou null quando ninguém leu ou não deu
// para ler. A aba Conexão (useConexaoDaCotacao) e a aba do Agente (useAgenteDaCotacao) leem cada uma a sua; as duas
// escrevem aqui, para a faixa dos dias guardados e os passos mudarem assim que a conexão fica pronta.
export const statusDaConexao = ref(null);
