// #4146 — o que o bloco "Pagamento" da gaveta diz, do que a apólice traz
// (`seguro.pagamento`, Carteira::Apresentacao::Pagamento). Função pura: devolve
// as frases pelo nome, com os valores ainda crus (`data` em segundos, `valor` em
// reais); quem desenha traduz e formata.
//
// A primeira linha é a próxima parcela, e a segunda, o que ainda vai vencer: é o
// que o cliente pergunta. As duas são só conta de data. A apólice não diz o que
// já foi pago, e a nota diz isso em todos os casos. No seguro cancelado não há
// próxima. Se alguma parcela não foi lida, a tela diz quantas leu e abre o PDF
// para conferir.
const A_VISTA = 1;

const frase = (nome, valores = {}, count = undefined) => ({
  nome,
  valores,
  count,
});
const NOTA = frase('NOTA');

const somaDe = parcelas =>
  parcelas.reduce((soma, { valor }) => soma + valor, 0);
const todasIguais = parcelas =>
  parcelas.every(({ valor }) => valor === parcelas[0].valor);

const quantasSao = ({ quantidade, valorDeCada, parcelas, incompleta }) => {
  const total = quantidade ?? parcelas.length;
  if (parcelas.length && !incompleta) {
    return todasIguais(parcelas)
      ? frase('IGUAIS', { total, valor: parcelas[0].valor })
      : frase('NO_TOTAL', { total, valor: somaDe(parcelas) });
  }
  return valorDeCada
    ? frase('IGUAIS', { total, valor: valorDeCada })
    : frase('SO_QUANTAS', { total });
};

const incompleto = pagamento => {
  const { quantidade, parcelas } = pagamento;
  const lidas = parcelas.length;
  if (!lidas) {
    return {
      forte: quantasSao(pagamento),
      notas: [frase('SEM_LER_AS_DATAS'), NOTA],
      conferir: true,
    };
  }
  const faltam = (quantidade ?? 0) - lidas;
  const sabeQuantas = faltam > 0;
  return {
    forte: sabeQuantas
      ? frase('LI_DAS', { lidas, total: quantidade })
      : frase('LI_NO_PDF', {}, lidas),
    notas: [
      sabeQuantas ? frase('FALTARAM', {}, faltam) : frase('PODE_FALTAR'),
      NOTA,
    ],
    conferir: true,
    ver: frase('VER_AS_QUE_LI', {}, lidas),
    esconder: frase('ESCONDER_AS_QUE_LI', {}, lidas),
  };
};

const quandoVence = ({ proxima, parcelas }, cancelado) => {
  if (cancelado || !parcelas.length) return null;
  if (proxima?.hoje) return frase('VENCE_HOJE');
  return frase(proxima ? 'VENCE' : 'VENCEU', { data: parcelas[0].vence });
};

const aVista = (pagamento, cancelado) => {
  const valor = pagamento.parcelas[0]?.valor ?? pagamento.valorDeCada;
  return {
    forte: valor ? frase('A_VISTA_DE', { valor }) : frase('A_VISTA'),
    segunda: quandoVence(pagamento, cancelado),
    notas: pagamento.incompleta ? [frase('SEM_LER_A_DATA'), NOTA] : [NOTA],
    conferir: pagamento.incompleta,
  };
};

const comAsParcelas = (pagamento, cancelado) => {
  const { parcelas, proxima, aVencer } = pagamento;
  const comum = {
    notas: [NOTA],
    ver: frase('VER', { count: parcelas.length }),
    esconder: frase('ESCONDER'),
  };
  const quantas = quantasSao(pagamento);
  if (cancelado) return { ...comum, forte: quantas };
  if (!proxima) {
    const ultima = parcelas[parcelas.length - 1];
    return {
      ...comum,
      forte: frase('ULTIMA_VENCEU', { data: ultima.vence }),
      segunda: quantas,
    };
  }
  return {
    ...comum,
    forte: proxima.hoje
      ? frase('PROXIMA_HOJE', { valor: proxima.valor })
      : frase('PROXIMA', { data: proxima.vence, valor: proxima.valor }),
    segunda: frase('A_VENCER', {
      quantas: aVencer.quantas,
      total: parcelas.length,
      valor: aVencer.valor,
    }),
  };
};

// -> { forte, segunda, forma, notas, conferir, ver, esconder }. Sem `forte`, a
// apólice só diz a forma de pagamento.
export const pagamentoDoSeguro = seguro => {
  const { pagamento } = seguro;
  const cancelado = Boolean(seguro.canceladoEm);
  const { forma, quantidade, parcelas } = pagamento;
  let caso = { notas: [frase('SEM_AS_PARCELAS'), NOTA] };
  if (pagamento.incompleta && (parcelas.length || quantidade !== A_VISTA)) {
    caso = incompleto(pagamento);
  } else if (quantidade === A_VISTA) caso = aVista(pagamento, cancelado);
  else if (parcelas.length) caso = comAsParcelas(pagamento, cancelado);
  else if (quantidade) {
    caso = {
      forte: quantasSao(pagamento),
      notas: [frase('SEM_AS_DATAS'), NOTA],
    };
  }
  return { ...caso, forma };
};
