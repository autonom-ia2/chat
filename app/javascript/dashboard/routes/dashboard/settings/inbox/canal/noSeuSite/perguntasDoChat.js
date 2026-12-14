// #3669 — as perguntas de antes de conversar (o "Formulário Chat Pré"). O servidor cria o formulário com textos em inglês
// ("Email Id", "Share your queries or comments here."), e o cliente do site lê exatamente o que está salvo. Quando o texto
// salvo é um desses padrões, a tela já propõe o texto em português; a pessoa confirma no "Salvar perguntas".
import { getPreChatFields } from 'dashboard/helper/preChat';

export const PERGUNTAS_PADRAO = ['fullName', 'emailAddress', 'phoneNumber'];

// Os textos que o servidor e a tela de sempre gravam por padrão (Channel::WebWidget#validate_pre_chat_options e
// dashboard/helper/preChat). Comparação exata: nada é adivinhado.
const ROTULOS_EM_INGLES = [
  'Email Id',
  'Email Address',
  'Full name',
  'Full Name',
  'Phone number',
  'Phone Number',
];
const EXEMPLOS_EM_INGLES = [
  'emailAddress',
  'fullName',
  'phoneNumber',
  'Please enter your email address',
  'Please enter your full name',
  'Please enter your phone number',
];
export const MENSAGEM_EM_INGLES = 'Share your queries or comments here.';

const textoPadrao = valor => (valor || '').trim();

// As perguntas como a tela mostra, na ordem salva, com as dos campos personalizados da conta no fim.
// `traduzir({ nome, campo })` devolve o texto em português de uma pergunta padrão ('ROTULO' ou 'EXEMPLO'). Sem ele (quem
// só pode ver), a tela mostra o que está salvo, em inglês ou não. `perguntasEmIngles` e `mensagemEmIngles` dizem o que o
// cliente vê em inglês no site: pergunta desligada não aparece lá, então não conta.
export const perguntasDoCanal = ({ inbox, atributos, traduzir }) => {
  const { pre_chat_message: mensagem, pre_chat_fields: campos } =
    getPreChatFields({
      preChatFormOptions: inbox.pre_chat_form_options || {},
      customAttributes: atributos,
    });
  // O ajudante da tela de sempre põe o nome do campo ("fullName") no exemplo vazio; o chat do site mostra o exemplo vazio.
  const salvos = inbox.pre_chat_form_options?.pre_chat_fields || [];
  const exemploVazio = nome =>
    salvos.some(({ name, placeholder }) => name === nome && !placeholder);
  let perguntasEmIngles = false;
  const perguntas = (campos || []).map(campo => {
    const padrao = Boolean(traduzir) && PERGUNTAS_PADRAO.includes(campo.name);
    const vazio = exemploVazio(campo.name);
    const rotuloEmIngles =
      padrao && ROTULOS_EM_INGLES.includes(textoPadrao(campo.label));
    const exemploEmIngles =
      padrao &&
      !vazio &&
      EXEMPLOS_EM_INGLES.includes(textoPadrao(campo.placeholder));
    if (campo.enabled && (rotuloEmIngles || exemploEmIngles))
      perguntasEmIngles = true;
    return {
      ...campo,
      label: rotuloEmIngles
        ? traduzir({ nome: campo.name, campo: 'ROTULO' })
        : campo.label,
      placeholder: exemploEmIngles
        ? traduzir({ nome: campo.name, campo: 'EXEMPLO' })
        : (!vazio && campo.placeholder) || '',
      enabled: Boolean(campo.enabled),
      required: Boolean(campo.required),
    };
  });
  const mensagemEmIngles =
    Boolean(traduzir) && textoPadrao(mensagem) === MENSAGEM_EM_INGLES;
  return {
    mensagem: mensagemEmIngles ? null : mensagem || '',
    perguntas,
    perguntasEmIngles,
    mensagemEmIngles,
    traduziu: perguntasEmIngles || mensagemEmIngles,
  };
};

// Subir ou descer uma pergunta na lista (no lugar de arrastar, que não funciona no teclado nem no dedo).
export const moverPergunta = (perguntas, indice, passo) => {
  const destino = indice + passo;
  if (destino < 0 || destino >= perguntas.length) return perguntas;
  const lista = [...perguntas];
  [lista[indice], lista[destino]] = [lista[destino], lista[indice]];
  return lista;
};
