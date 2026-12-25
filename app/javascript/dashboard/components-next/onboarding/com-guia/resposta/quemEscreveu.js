import {
  nomeOuTelefone,
  telefoneNoTexto,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

// O nome de quem escreveu. Contato sem nome aparece pelo número, no jeito do
// país da pessoa.
export const quemEscreveu = (nome, telefone) =>
  telefone && nomeOuTelefone(nome, telefone) !== nome
    ? telefoneNoTexto(telefone)
    : nome;
