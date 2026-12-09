// Consulta repetida que não atropela (#3599): a próxima só é marcada depois que a anterior termina (deu certo ou não),
// para que um servidor lento não acumule pedidos da mesma tela. Com a aba escondida, para; quando a aba aparece de novo,
// consulta na hora e volta ao ritmo. Devolve a função que para tudo (chamar ao fechar e ao desmontar).
export const consultaEmLaco = (consultar, intervaloMs) => {
  let ativo = true;
  let rodando = false;
  let proxima = null;

  const parada = () => !ativo || document.hidden;

  const rodar = async () => {
    proxima = null;
    if (parada() || rodando) return;
    rodando = true;
    try {
      await consultar();
    } catch (_) {
      // Quem consulta decide o que mostrar na falha; o laço só segue para a próxima.
    } finally {
      rodando = false;
    }
    if (!parada()) proxima = setTimeout(rodar, intervaloMs);
  };

  const aoMudarDeAba = () => {
    if (document.hidden) {
      clearTimeout(proxima);
      proxima = null;
    } else if (!proxima) rodar();
  };

  document.addEventListener('visibilitychange', aoMudarDeAba);
  rodar();

  return () => {
    ativo = false;
    clearTimeout(proxima);
    proxima = null;
    document.removeEventListener('visibilitychange', aoMudarDeAba);
  };
};
