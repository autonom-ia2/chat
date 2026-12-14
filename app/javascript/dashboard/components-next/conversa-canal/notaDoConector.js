// Nota técnica antiga do conector WAHA (#1941, item 2; #3464). Quando uma mensagem do
// WhatsApp não chega, ou uma resposta não sai, depois das tentativas, o conector grava
// na conversa uma nota privada com um texto técnico que começa sempre pelo mesmo
// título. Na tela, ela vira a linha de aviso da conversa, com um texto curto para quem
// atende. As notas novas já chegam tratadas pelo servidor (Waha::NotaDoConector, #1951;
// Waha::NotaDeEnvio, #3464); esta peça cuida das que ficaram gravadas.
import { INBOX_TYPES } from 'dashboard/helper/inbox';

// Os títulos exatos que o conector escreve (o ⚠️ é U+26A0 U+FE0F).
export const PREFIXO_DA_NOTA_DO_CONECTOR =
  '⚠️ **Não foi possível receber uma mensagem do WhatsApp**';
export const PREFIXO_DA_NOTA_DE_ENVIO =
  '⚠️ **Não foi possível enviar uma mensagem no WhatsApp.**';

// Título da nota => texto curto que aparece no lugar dela.
const AVISOS = [
  [PREFIXO_DA_NOTA_DO_CONECTOR, 'CONVERSA_CANAL.NOTA_DO_CONECTOR.AVISO'],
  [PREFIXO_DA_NOTA_DE_ENVIO, 'CONVERSA_CANAL.NOTA_DO_CONECTOR.AVISO_ENVIO'],
];

const ehCaixaDoWaha = caixa =>
  caixa?.channel_type === INBOX_TYPES.API && Boolean(caixa?.waha_provider);

// A chave do texto curto, ou null. Só a nota privada, numa caixa WAHA comum, que
// começa por um dos títulos do conector. Mensagem do cliente ou nota de atendente
// com outro começo ficam como estão.
export const avisoDaNotaDoConector = ({ caixa, privada, conteudo }) => {
  if (privada !== true || typeof conteudo !== 'string' || !ehCaixaDoWaha(caixa))
    return null;

  const aviso = AVISOS.find(([prefixo]) => conteudo.startsWith(prefixo));
  return aviso ? aviso[1] : null;
};

export const ehNotaDoConector = dados => avisoDaNotaDoConector(dados) !== null;
