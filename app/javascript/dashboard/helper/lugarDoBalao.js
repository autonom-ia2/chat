// Onde o balão "é aqui" cabe sem cobrir o que a pessoa precisa ler (#4087).
export const BALAO = { largura: 96, altura: 28 };
const ENCOSTA = 5; // pisa na borda do anel, sem chegar ao alvo
const BORDA = 4; // nunca encosta na borda da janela

const area = (a, b) =>
  Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) *
  Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top));

const caixa = (left, top, largura) => ({
  left,
  top,
  right: left + largura,
  bottom: top + BALAO.altura,
});

const entre = (valor, limite) => Math.max(BORDA, Math.min(valor, limite));

// O que está desenhado embaixo da caixa: botões e campos inteiros, e as linhas de texto soltas.
const ocupado = balao => {
  const donos = new Set();
  const largura = balao.right - balao.left;
  [0, 0.25, 0.5, 0.75, 1].forEach(x => {
    [0.1, 0.5, 0.9].forEach(y => {
      const el = document.elementFromPoint?.(
        balao.left + largura * x,
        balao.top + BALAO.altura * y
      );
      if (el) donos.add(el.closest('button, a, input, textarea') || el);
    });
  });
  return [...donos].flatMap(el => {
    if (el.matches('button, a, input, textarea')) {
      return [el.getBoundingClientRect()];
    }
    return [...el.childNodes]
      .filter(no => no.nodeType === Node.TEXT_NODE && no.textContent.trim())
      .flatMap(no => {
        const linha = document.createRange();
        linha.selectNodeContents(no);
        return [...linha.getClientRects()];
      });
  });
};

// `anel`: { top, left, width, height } na janela. Prefere em cima e no meio; se cobriria texto, tenta as pontas, embaixo
// e os lados, e fica com o que cobre menos. Alvo do tamanho da janela: o balão vai dentro dele. `pe`: onde a tela acaba.
export const lugarDoBalao = (
  anel,
  largura = BALAO.largura,
  pe = window.innerHeight
) => {
  const direita = anel.left + anel.width;
  const fim = anel.top + anel.height;
  const limite = window.innerWidth - largura - BORDA;
  const meio = anel.left + (anel.width - largura) / 2;
  const colunas = [meio, anel.left, direita - largura].map(left =>
    entre(left, limite)
  );
  const meiaAltura = anel.top + (anel.height - BALAO.altura) / 2;
  // Dos lados, chega para dentro da janela se só pisa na borda do anel.
  const aDireita = Math.min(direita, limite);
  const aEsquerda = Math.max(anel.left - largura, BORDA);
  const cabe = [
    ...colunas.map(left => ({
      lado: 'acima',
      ...caixa(left, anel.top - BALAO.altura + ENCOSTA, largura),
    })),
    ...colunas.map(left => ({
      lado: 'abaixo',
      ...caixa(left, fim - ENCOSTA, largura),
    })),
    ...(direita - aDireita <= ENCOSTA
      ? [{ lado: 'direita', ...caixa(aDireita, meiaAltura, largura) }]
      : []),
    ...(aEsquerda + largura - anel.left <= ENCOSTA
      ? [{ lado: 'esquerda', ...caixa(aEsquerda, meiaAltura, largura) }]
      : []),
  ].filter(c => c.top >= BORDA && c.bottom <= pe - BORDA);
  if (!cabe.length) {
    return {
      lado: 'dentro',
      ...caixa(colunas[0], Math.max(anel.top, 0) + 8, largura),
    };
  }
  let menos = Infinity;
  let melhor = null;
  cabe.some(c => {
    const cobre = ocupado(c).reduce((soma, texto) => soma + area(c, texto), 0);
    if (cobre < menos) {
      menos = cobre;
      melhor = c;
    }
    return !cobre;
  });
  return melhor;
};
