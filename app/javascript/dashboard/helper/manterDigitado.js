const emTexto = valor => JSON.stringify(valor ?? '');

// Lista de tamanho fixo (os dias da semana): cada campo de cada item é um campo,
// para a hora de abrir que a pessoa mexeu não segurar a de fechar, nem os outros
// dias. `juntarItens` desfaz.
export const separarItens = (nome, itens) =>
  Object.fromEntries(
    itens.flatMap((item, i) =>
      Object.entries(item).map(([campo, valor]) => [
        `${nome}.${i}.${campo}`,
        valor,
      ])
    )
  );
export const juntarItens = (nome, campos) => {
  const itens = [];
  Object.entries(campos).forEach(([chave, valor]) => {
    const [lista, i, campo] = chave.split('.');
    if (lista === nome) itens[i] = { ...itens[i], [campo]: valor };
  });
  return itens;
};

// Lista de escolhidos que vai inteira ao servidor: sobre a de agora, só o que a
// pessoa marcou e desmarcou desde a que ela viu (`antes`).
export const juntarEscolhidos = (antes, naTela, agora) => [
  ...agora.filter(id => naTela.includes(id) || !antes.includes(id)),
  ...naTela.filter(id => !antes.includes(id) && !agora.includes(id)),
];

// O formulário copia o que veio do servidor e a pessoa edita a cópia. Quando o
// dado muda por fora (o Guia, um colega), entra só no campo que ela não mexeu:
// o que ela digitou fica (#4084). Campo mexido é o que está diferente da última
// cópia. `chave` é de quem são os dados: mudou o registro, vem tudo de novo.
export const criarManterDigitado = () => {
  let ultimaCopia = null;
  let ultimaChave;
  return (doServidor, naTela, chave) => {
    const anterior = chave === ultimaChave ? ultimaCopia : null;
    const campos = Object.entries(doServidor);
    ultimaCopia = Object.fromEntries(
      campos.map(([campo, valor]) => [campo, emTexto(valor)])
    );
    ultimaChave = chave;
    if (!anterior) return doServidor;
    return Object.fromEntries(
      campos.map(([campo, valor]) => [
        campo,
        emTexto(naTela[campo]) === anterior[campo] ? valor : naTela[campo],
      ])
    );
  };
};
