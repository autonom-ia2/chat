// #3482 — o "Só se" com "e" e "ou". A receita guarda `gatilho.filtros` como uma
// lista (todos valem, o "e") em que cada item é uma condição ou um grupo
// (`{ todas: [...] }` = e, `{ alguma: [...] }` = ou). O motor já entende isso, e
// esta tela só passa a montar. Nada muda na receita nem nas já salvas.
//
// A tela lê a lista em duas camadas, sem parênteses:
//   - o topo: "todas são verdade" ou "pelo menos uma é verdade" (`modo`) e as
//     linhas dele (`itens`);
//   - um grupo dentro do topo, com a mesma escolha e só condições nele.
// "Pelo menos uma" no topo é guardado como um único grupo `{ alguma }` na lista,
// o que vale o mesmo que ele sozinho.
//
// O caminho de uma condição na tela é `[i]` (linha do topo) ou `[i, j]` (linha
// `j` do grupo `i`); `-1` no fim é a linha nova.

export const TODAS = 'todas';
export const ALGUMA = 'alguma';
export const MODOS = [TODAS, ALGUMA];

export const modoDe = item => {
  if (item?.todas) return TODAS;
  return item?.alguma ? ALGUMA : null;
};
export const filhasDe = item => item?.[modoDe(item)] || [];
export const ehGrupo = item => Boolean(modoDe(item));
// O grupo que a tela monta: só condições dentro dele. O que o Guia monta mais
// fundo (grupo dentro de grupo dentro de grupo) segue como frase.
export const grupoEditavel = item =>
  ehGrupo(item) && filhasDe(item).every(filha => !ehGrupo(filha));
// O topo editável: nenhum item é um grupo fundo demais para a tela montar.
const topoMontavel = itens =>
  itens.every(item => !ehGrupo(item) || grupoEditavel(item));

// O topo da lista: o modo e as linhas. Um item só que seja grupo vale como o
// topo (um "e" ou "ou" sozinho na lista é o mesmo que o grupo).
export const raiz = filtros => {
  const lista = filtros || [];
  if (lista.length === 1 && ehGrupo(lista[0])) {
    const [unico] = lista;
    const itens = filhasDe(unico);
    // Um grupo fundo não vira topo: ficaria sem como editar.
    if (topoMontavel(itens)) return { modo: modoDe(unico), itens };
  }
  return { modo: TODAS, itens: lista };
};

// Sobrando um grupo só no topo "todas", ele fica dentro de um `{ todas }`: sozinho
// na lista, a tela o leria como o topo ("pelo menos uma") e as linhas dele
// perderiam a caixa, e a próxima condição entraria como "ou".
export const montar = (modo, itens) => {
  if (!itens.length) return [];
  if (modo === ALGUMA) return [{ alguma: itens }];
  return itens.length === 1 && ehGrupo(itens[0]) ? [{ todas: itens }] : itens;
};

const trocar = (lista, indice, valor) =>
  lista.map((item, i) => (i === indice ? valor : item));
const tirarDe = (lista, indice) => lista.filter((_, i) => i !== indice);

const contrario = modo => (modo === ALGUMA ? TODAS : ALGUMA);

// Um grupo com a mesma escolha do topo não serve para nada: "A ou (B ou C)" é
// "A ou B ou C". Ao trocar o topo, ele se desmancha nas condições dele, o que
// vale o mesmo que o grupo valia. Nunca inverte o grupo: isso mudaria o que a
// automação faz sem a pessoa pedir.
export const trocarModoDoTopo = (filtros, modo) =>
  montar(
    modo,
    raiz(filtros).itens.flatMap(item =>
      grupoEditavel(item) && modoDe(item) === modo ? filhasDe(item) : [item]
    )
  );

export const trocarModoDoGrupo = (filtros, indice, modo) => {
  const { modo: doTopo, itens } = raiz(filtros);
  const grupo = itens[indice];
  if (!grupoEditavel(grupo)) return filtros;
  return montar(doTopo, trocar(itens, indice, { [modo]: filhasDe(grupo) }));
};

// Põe a condição no caminho: troca a que está lá ou, com -1, acrescenta.
export const colocar = (filtros, caminho, condicao) => {
  const { modo, itens } = raiz(filtros);
  const [indice, dentro] = caminho;
  if (caminho.length === 1)
    return montar(
      modo,
      indice < 0 ? [...itens, condicao] : trocar(itens, indice, condicao)
    );
  const grupo = itens[indice];
  const filhas = filhasDe(grupo);
  const novas =
    dentro < 0 ? [...filhas, condicao] : trocar(filhas, dentro, condicao);
  return montar(modo, trocar(itens, indice, { [modoDe(grupo)]: novas }));
};

// Um grupo novo no fim do topo, com a primeira condição dentro. Começa com a
// escolha contrária à do topo: é para isso que se põe um grupo.
export const porGrupo = (filtros, condicao) => {
  const { modo, itens } = raiz(filtros);
  return montar(modo, [...itens, { [contrario(modo)]: [condicao] }]);
};

// Tira a condição do caminho. A última de um grupo leva o grupo junto: grupo
// vazio, no motor, deixaria passar tudo ("todas") ou nada ("alguma").
export const tirar = (filtros, caminho) => {
  const { modo, itens } = raiz(filtros);
  const [indice, dentro] = caminho;
  if (caminho.length === 1) return montar(modo, tirarDe(itens, indice));
  const grupo = itens[indice];
  const restam = tirarDe(filhasDe(grupo), dentro);
  return montar(
    modo,
    restam.length
      ? trocar(itens, indice, { [modoDe(grupo)]: restam })
      : tirarDe(itens, indice)
  );
};

export const tirarGrupo = (filtros, indice) => {
  const { modo, itens } = raiz(filtros);
  return montar(modo, tirarDe(itens, indice));
};

// A condição no caminho (ou null), para o painel abrir.
export const noCaminho = (filtros, caminho) => {
  const { itens } = raiz(filtros);
  const [indice, dentro] = caminho;
  const item = itens[indice];
  if (caminho.length === 1) return item || null;
  return filhasDe(item)[dentro] || null;
};

// O caminho de "condicao@3", "condicao@3.1", "condicao@3.novo", "condicao@novo"
// e "condicao@grupo" (a primeira condição de um grupo novo).
export const caminhoDaChave = texto => {
  if (texto === 'novo') return { caminho: [-1] };
  if (texto === 'grupo') return { caminho: [-1], grupo: true };
  const caminho = texto
    .split('.')
    .map(parte => (parte === 'novo' ? -1 : Number(parte)));
  const valido =
    caminho.length <= 2 && caminho.every(parte => Number.isInteger(parte));
  return valido ? { caminho } : null;
};

export const chaveDoCaminho = caminho =>
  caminho.map(parte => (parte < 0 ? 'novo' : parte)).join('.');

// Quantas condições (as folhas) a lista tem, para a tela dizer "e" ou "ou" só
// quando há com o que juntar.
export const contar = filtros =>
  (filtros || []).reduce(
    (total, item) => total + (ehGrupo(item) ? contar(filhasDe(item)) : 1),
    0
  );

// O resumo para a pessoa ler: o topo com as linhas, e cada grupo como uma peça
// só, com a escolha dele. `frase` diz uma condição em palavras.
export const resumo = (filtros, frase) => {
  const { modo, itens } = raiz(filtros);
  return {
    modo,
    partes: itens.map(item =>
      grupoEditavel(item)
        ? {
            grupo: {
              modo: modoDe(item),
              partes: filhasDe(item).map(filha => ({ frase: frase(filha) })),
            },
          }
        : { frase: frase(item) }
    ),
  };
};

// O resultado do ensaio (`filtros`: a mesma forma da lista, com `passou` em cada
// nó) casado com a lista da receita, em linhas para a tela: a condição ou o
// grupo, se passou e o recuo. Vazio quando a forma não bate (a tela fica com a
// frase de sempre).
const casar = (filtros, detalhes, nivel) => {
  if (!Array.isArray(detalhes) || detalhes.length !== filtros.length)
    return null;
  const linhas = [];
  for (let indice = 0; indice < filtros.length; indice += 1) {
    const item = filtros[indice];
    const { passou, filhas } = detalhes[indice];
    if (ehGrupo(item)) {
      const dentro = casar(filhasDe(item), filhas, nivel + 1);
      if (!dentro) return null;
      linhas.push({ modo: modoDe(item), passou, nivel }, ...dentro);
    } else {
      linhas.push({ condicao: item, passou, nivel });
    }
  }
  return linhas;
};

export const linhasDoEnsaio = (filtros, detalhes) =>
  casar(filtros || [], detalhes, 0) || [];
