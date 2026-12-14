// #3649 — abre o e-mail pronto no programa de e-mail da pessoa. Na mesma aba: sem programa de e-mail, uma aba nova
// ficaria em branco, aberta à toa. Num arquivo à parte para o teste trocar a navegação.
export const abrirEmail = endereco => {
  window.location.href = endereco;
};
