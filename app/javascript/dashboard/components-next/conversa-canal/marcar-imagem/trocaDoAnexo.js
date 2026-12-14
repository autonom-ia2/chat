// Troca do anexo pela imagem marcada (#3328). O arquivo passa pelo caminho de sempre da
// caixa de resposta (limite de tamanho, envio direto), com a `troca` junto dele: ela diz
// qual anexo sai e como a troca terminou. Com internet ruim, a janela não fica presa:
// um minuto sem andar, a troca falha e o que chegar depois não mexe no anexo.
export const TEMPO_PARADA = 60000;

export const trocarAnexo = ({ anexo, arquivo, enviar }) =>
  new Promise((resolve, reject) => {
    let relogio = null;
    let aberta = true;
    const encerrar = desfecho => valor => {
      if (!aberta) return;
      aberta = false;
      clearTimeout(relogio);
      desfecho(valor);
    };
    const troca = {
      anexo,
      valendo: () => aberta,
      andou: () => {
        clearTimeout(relogio);
        if (aberta) relogio = setTimeout(troca.falhar, TEMPO_PARADA);
      },
      terminar: encerrar(resolve),
      // Recebe { limite } quando a imagem marcada passou do tamanho da caixa.
      falhar: encerrar(reject),
    };
    troca.andou();
    enviar({
      name: arquivo.name,
      type: arquivo.type,
      size: arquivo.size,
      file: arquivo,
      comoDocumento: anexo.comoDocumento,
      troca,
    });
  });

// Põe o anexo novo no lugar do antigo, pela referência. Se ele já saiu da lista (removido
// ou conversa trocada) ou o tempo passou, nada entra. O arquivo guardado não leva a
// `troca`: ela segura o anexo antigo na memória.
export const concluirTroca = (anexos, novo, troca) => {
  const lugar = anexos.indexOf(troca.anexo);
  if (!troca.valendo() || lugar === -1) {
    troca.falhar();
    return;
  }
  anexos.splice(lugar, 1, {
    ...novo,
    resource: { ...novo.resource, troca: undefined },
    marcada: true,
  });
  troca.terminar();
};
