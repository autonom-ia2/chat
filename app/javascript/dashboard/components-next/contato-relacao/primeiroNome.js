// #4009 — o primeiro nome do contato para as frases da tela ("Ana é uma pessoa próxima…"). No Instagram o nome costuma
// começar por um emoji: vale a primeira parte com maiúscula e minúscula. Alfabeto que não tem as duas fica com a
// primeira parte (a mesma regra do servidor, Operate::ComPessoaProxima). Nome que é só telefone sai inteiro.
import {
  nomeDoContatoNaTela,
  nomeEhTelefone,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

export const primeiroNomeDoContato = contato => {
  const nome = nomeDoContatoNaTela(contato).trim();
  if (nomeEhTelefone(nome)) return nome;
  const partes = nome.split(' ').filter(Boolean);
  return (
    partes.find(parte => parte.toUpperCase() !== parte.toLowerCase()) ||
    partes[0] ||
    ''
  );
};
