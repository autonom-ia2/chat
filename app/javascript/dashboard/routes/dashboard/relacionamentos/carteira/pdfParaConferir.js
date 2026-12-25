// #4066 — o PDF guardado que está diferente do cadastro. O servidor manda em
// cada seguro `pdfParaConferir`: { caso, versao, segurado, mudancas: [{ campo,
// antes, noPdf }] }, ou nulo quando não há o que conferir. Aqui moram os casos,
// o que se pode responder a cada um e a conta do que difere entre dois valores.
export const CASOS = {
  IGUAL: 'igual',
  RENOVACAO: 'renovacao',
  OUTRO: 'outro',
  NUMERO: 'numero',
  NAO_E_APOLICE: 'nao_e_apolice',
};

export const USAR = {
  PDF: 'pdf',
  CADASTRO: 'cadastro',
  CERTO: 'certo',
  APOLICE_NOVA: 'apolice_nova',
  E_APOLICE: 'e_apolice',
};

// Só letra e número contam, como no servidor (Carteira::Chave): ponto, traço e
// espaço não são diferença.
const conta = letra =>
  letra.toLowerCase() !== letra.toUpperCase() || (letra >= '0' && letra <= '9');
const soOQueConta = texto =>
  [...texto].filter(conta).map(letra => letra.toUpperCase());

// Os dois textos dizem a mesma coisa? Acento também não conta.
export const mesmoTexto = (um, outro) => {
  const [a, b] = [um, outro].map(texto =>
    soOQueConta(String(texto ?? '').normalize('NFD')).join('')
  );
  return a === b;
};

// O valor do PDF em pedaços, dizendo quais diferem do cadastro: `[{ texto,
// difere }]`. Com tamanhos diferentes não dá para casar letra com letra: volta
// um pedaço só, sem marca.
export const pedacosQueDiferem = (noCadastro, noPdf) => {
  const antes = soOQueConta(noCadastro);
  if (antes.length !== soOQueConta(noPdf).length) {
    return [{ texto: noPdf, difere: false }];
  }
  let posicao = 0;
  return [...noPdf].reduce((pedacos, letra) => {
    let difere = false;
    if (conta(letra)) {
      difere = antes[posicao] !== letra.toUpperCase();
      posicao += 1;
    }
    const ultimo = pedacos.at(-1);
    if (ultimo?.difere !== difere)
      return [...pedacos, { texto: letra, difere }];
    return [...pedacos.slice(0, -1), { texto: ultimo.texto + letra, difere }];
  }, []);
};
