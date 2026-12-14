// A lista ou os botões que outra empresa mandou pelo WhatsApp comum (#3327). O servidor
// guarda em `received_options` (Waha::RichNative::Inbound::Options) e só em mensagem
// recebida: { kind: 'list' | 'buttons', button?, text, sections: [{ title?, options: [...] }] }.
// Aceita a mensagem da lista (snake_case) e a do balão (camelCase). Sem a chave, null.
const guardadas = atributos =>
  atributos?.receivedOptions ?? atributos?.received_options;

export const opcoesRecebidas = atributos => {
  const dados = guardadas(atributos);
  if (!dados?.sections?.length) return null;
  return {
    lista: dados.kind === 'list',
    botao: dados.button || '',
    secoes: dados.sections,
    opcoes: dados.sections.flatMap(secao => secao.options),
  };
};

// O `content` termina com as opções escritas, para a busca, a IA e o aplicativo. Onde a tela
// já mostra as opções, ou só uma linha, vale o texto que chegou (`text`). Editada depois, o
// `content` já é o texto novo.
export const semOpcoesNoTexto = (texto, atributos) => {
  const original = guardadas(atributos)?.text;
  const editada = atributos?.editedAt ?? atributos?.edited_at;
  return typeof original === 'string' && !editada ? original : texto;
};
