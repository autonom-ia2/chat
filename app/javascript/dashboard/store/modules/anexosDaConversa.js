// #4083 — os anexos de uma conversa com o Guia ou com o Copiloto da equipe, do
// campo de digitar ao balão. As duas conversas guardam os seus no próprio
// `state` ({ messages, arquivos }) e dividem estas regras.
//
// Cada arquivo: { id, nome, tipo, previa, estado, signedId, turno, arquivo,
// subida }. `estado` é subindo | pronto | erro; `turno` é a mensagem que o levou
// (`null` enquanto espera no campo); `arquivo` é o do aparelho, guardado para
// tentar de novo; `subida` é a promessa do envio em curso.
const revogar = url => {
  if (url) URL.revokeObjectURL(url);
};

// Os do campo viram o que o balão mostra.
const noBalao = ({ id, nome, tipo, previa, estado }) => ({
  id,
  nome,
  tipo,
  previa,
  estado,
});

export const criarAnexosDaConversa = state => {
  let nextArquivoId = 1;

  const arquivosPendentes = () => state.arquivos.filter(item => !item.turno);

  const arquivosDaMensagem = id =>
    state.arquivos.filter(item => item.turno === id);

  // Os que esperavam no campo passam a ser desta mensagem (como no WhatsApp) e
  // continuam na lista da conversa: são lidos a cada pergunta. Sem `todos`, só os
  // que já subiram.
  const levarAnexos = (mensagemId, { todos = false } = {}) =>
    arquivosPendentes()
      .filter(item => todos || item.estado === 'pronto')
      .map(item => {
        item.turno = mensagemId;
        return noBalao(item);
      });

  const addArquivo = (
    nome,
    { tipo = 'documento', previa = null, arquivo = null } = {}
  ) => {
    const id = nextArquivoId;
    nextArquivoId += 1;
    state.arquivos.push({
      id,
      nome,
      estado: 'subindo',
      signedId: null,
      tipo,
      previa,
      turno: null,
      arquivo,
      subida: null,
    });
    return id;
  };

  // A mensagem que volta para a conversa traz os arquivos dela: o que não tinha
  // subido vai de novo com o "Tentar de novo".
  const recolocarAnexos = (mensagemId, arquivos) =>
    arquivos.map(({ nome, tipo, arquivo, signedId }) => {
      const id = addArquivo(nome, {
        tipo,
        previa: tipo === 'imagem' ? URL.createObjectURL(arquivo) : null,
        arquivo,
      });
      const item = state.arquivos.find(a => a.id === id);
      Object.assign(item, {
        turno: mensagemId,
        estado: signedId ? 'pronto' : 'erro',
        signedId: signedId || null,
      });
      return noBalao(item);
    });

  const guardarSubida = (id, subida) => {
    const item = state.arquivos.find(a => a.id === id);
    if (item) item.subida = subida;
  };

  // Devolve `false` quando o arquivo saiu da lista no meio do envio (removido ou
  // "Nova conversa"): quem chama não deve tratar o envio como parte da conversa.
  const marcarArquivo = (id, estado, signedId = null) => {
    const item = state.arquivos.find(a => a.id === id);
    if (!item) return false;
    item.estado = estado;
    item.signedId = signedId;
    const noEnvio = state.messages
      .find(m => m.id === item.turno)
      ?.anexos.find(anexo => anexo.id === id);
    if (noEnvio) noEnvio.estado = estado;
    return true;
  };

  const removeArquivo = id => {
    const indice = state.arquivos.findIndex(item => item.id === id);
    if (indice < 0) return;
    revogar(state.arquivos[indice].previa);
    state.arquivos.splice(indice, 1);
  };

  // O que vai com a pergunta: os arquivos das mensagens que já subiram. O que
  // espera no campo só vai com a mensagem que o levar.
  const arquivosProntos = () =>
    state.arquivos
      .filter(item => item.turno && item.estado === 'pronto')
      .map(item => item.signedId);

  const mensagem = id => state.messages.find(m => m.id === id);

  // A mensagem que espera os anexos subirem, ou a vez dela, ainda não foi
  // perguntada: fica fora do histórico das outras.
  const marcarEsperando = (id, esperando) => {
    const registro = mensagem(id);
    if (registro) registro.esperando = esperando;
  };

  const marcarNaoEnviada = id => {
    const registro = mensagem(id);
    if (!registro) return;
    registro.esperando = false;
    registro.naoEnviada = true;
  };

  // "Tentar de novo": volta a ser a última mensagem da conversa.
  const reenviar = id => {
    const indice = state.messages.findIndex(m => m.id === id);
    if (indice < 0) return null;
    const [registro] = state.messages.splice(indice, 1);
    registro.naoEnviada = false;
    state.messages.push(registro);
    return state.messages[state.messages.length - 1];
  };

  // Um arquivo foi recusado depois do envio: o balão sai, e os outros voltam para
  // o campo. -> o texto que a pessoa tinha escrito.
  const devolverAoCampo = id => {
    const indice = state.messages.findIndex(m => m.id === id);
    arquivosDaMensagem(id).forEach(item => {
      item.turno = null;
    });
    return state.messages.splice(indice, 1)[0].texto;
  };

  // O que vai de histórico com a pergunta: [{ role, content }]. O aviso de que a resposta
  // não veio (`falha`, do Copiloto) não é fala do agente.
  const toHistory = () =>
    state.messages
      .filter(
        m => m.message?.content && !m.esperando && !m.naoEnviada && !m.falha
      )
      .map(m => ({
        role: m.message_type === 'assistant' ? 'assistant' : 'user',
        content: m.message.content,
      }));

  return {
    arquivosPendentes,
    arquivosDaMensagem,
    levarAnexos,
    recolocarAnexos,
    addArquivo,
    guardarSubida,
    marcarArquivo,
    removeArquivo,
    arquivosProntos,
    marcarEsperando,
    marcarNaoEnviada,
    reenviar,
    devolverAoCampo,
    toHistory,
  };
};
