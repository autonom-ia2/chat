const emTexto = valor => JSON.stringify(valor ?? '');

// Lista de tamanho fixo (os dias da semana): cada item é um campo, para o dia que
// a pessoa mexeu não segurar os outros. `juntarItens` desfaz.
export const separarItens = (nome, itens) =>
  Object.fromEntries(itens.map((item, i) => [`${nome}.${i}`, item]));
export const juntarItens = (nome, campos) =>
  Object.keys(campos)
    .filter(campo => campo.startsWith(`${nome}.`))
    .map(campo => campos[campo]);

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
