// O texto que o conector do WAHA grava (#1732). Ele converte a formatação do app para
// markdown antes de gravar: *negrito* vira **negrito**, _itálico_ vira *itálico* e ~riscado~
// vira ~~riscado~~ (waha, apps/chatwoot/messages/to/chatwoot/utils/markdown.ts). O leitor
// (formatacaoWhatsapp.js) anda o texto do mesmo jeito; aqui fica só o que muda: quem faz par
// com quem entre os asteriscos e quais linhas o próprio conector escreve.

// Linhas dos modelos de texto do conector (i18n/locales/pt-BR.yaml). São escritas DEPOIS da
// conversão, com um asterisco para negrito, então são lidas como o app lê.
const LINHAS_DO_CONECTOR = new Set([
  '*📱 Enviado do WhatsApp*',
  '*📱 Enviado via API*',
  '❌ *Esta mensagem foi excluída no WhatsApp*',
  '✏️ *Editado no WhatsApp*',
  '*Reação removida*',
]);
const INICIO_DA_REACAO = '*Reagiu com* ';
// A 1ª linha da mensagem de grupo: quem falou. Com dois asteriscos foi o cliente que digitou.
export const INICIO_DO_GRUPO = '👥 *';

export const linhaDoConector = (linha, posicao) =>
  LINHAS_DO_CONECTOR.has(linha) ||
  linha.startsWith(INICIO_DA_REACAO) ||
  (posicao === 0 &&
    linha.startsWith(INICIO_DO_GRUPO) &&
    !linha.startsWith(`${INICIO_DO_GRUPO}*`));

const MAIOR_SEQUENCIA = 3;

// Um par inteiro: 1 asterisco, 2, ou 3 (negrito por fora e itálico por dentro).
const parInteiro = (de, fim, tamanho) =>
  tamanho === MAIOR_SEQUENCIA
    ? [
        { de, fim: fim + 1, largura: 2 },
        { de: de + 2, fim, largura: 1 },
      ]
    : [{ de, fim, largura: tamanho }];

// Os pares de asteriscos de uma linha. `sequencias`: { posicao, tamanho, abre, fecha }, na
// ordem. Quem fecha procura primeiro uma abertura do mesmo tamanho; sem ela, desconta da mais
// próxima (*a **b***, ***a* b**). Par que deixa asterisco sobrando não é formatação: é texto.
const parear = sequencias => {
  const pares = [];
  const abertas = [];

  const fecharIgual = ({ posicao, tamanho }) => {
    const qual = abertas.findLastIndex(a => a.resta === tamanho);
    if (qual < 0) return false;
    const [abertura] = abertas.splice(qual);
    abertura.resta = 0;
    parInteiro(abertura.posicao, posicao, tamanho).forEach(par =>
      pares.push({ ...par, abertura, sobra: 0 })
    );
    return true;
  };

  const fecharDescontando = ({ posicao, tamanho }) => {
    const novos = [];
    let resta = tamanho;
    while (resta && abertas.length) {
      const abertura = abertas[abertas.length - 1];
      const largura = Math.min(abertura.resta, resta, 2);
      abertura.resta -= largura;
      novos.push({
        de: abertura.posicao + abertura.resta,
        fim: posicao + tamanho - resta,
        largura,
        abertura,
      });
      resta -= largura;
      if (!abertura.resta) abertas.pop();
    }
    pares.push(...novos.map(par => ({ ...par, sobra: resta })));
    return novos.length > 0;
  };

  sequencias.forEach(sequencia => {
    if (sequencia.tamanho > MAIOR_SEQUENCIA) return;
    const fechou =
      sequencia.fecha &&
      (fecharIgual(sequencia) || fecharDescontando(sequencia));
    if (sequencia.abre && !fechou) {
      abertas.push({ posicao: sequencia.posicao, resta: sequencia.tamanho });
    }
  });
  return pares.filter(par => !par.abertura.resta && !par.sobra);
};

// O conector protege o endereço http(s) até o próximo espaço e leva junto o asterisco colado
// no fim dele, então "*veja https://x.com*" fica como o cliente escreveu: um é negrito.
const coladoNoEndereco = (itens, { fim }) => {
  const antes = itens.slice(0, fim);
  const palavra = antes
    .slice(antes.findLastIndex(item => item === ' ' || item === '\t') + 1)
    .map(item => item.texto ?? item)
    .join('');
  return palavra.includes('https://') || palavra.includes('http://');
};

// Map: posição da abertura → { tipo, largura, fim }. Um asterisco é itálico; dentro de outro
// itálico é o negrito que o conector não converteu (_*a* b_ vira **a* b*).
export const marcasDoConector = (itens, sequencias) => {
  const pares = parear(sequencias).sort((a, b) => a.de - b.de);
  pares.forEach(par => {
    const emVolta = pares.filter(p => p.de < par.de && p.fim > par.fim).at(-1);
    const negrito =
      par.largura === 2 ||
      coladoNoEndereco(itens, par) ||
      emVolta?.tipo === 'italico';
    par.tipo = negrito ? 'negrito' : 'italico';
  });
  return new Map(pares.map(par => [par.de, par]));
};
