-- App da Layanne (15.2 + 14.47): a aplicacao no CDB "Porquinho" do Inter e
-- confirmada como Guardar pela regra propria (passo 4d). Se o cofrinho
-- tambem for escolhido como poupanca, o movimento do cofrinho vira interno:
-- o dinheiro conta uma vez so, qualquer que seja a ordem de processamento.
-- Descricoes ficticias no formato dos bancos (repositorio publico).
begin;

set role postgres;
create extension if not exists pgtap with schema extensions;
set search_path = public, extensions;

select plan(5);

create function pg_temp.estado(i uuid) returns text language sql as $$
  select estado || '/' || coalesce(vinculo_tipo, '') from transacoes_bancarias where id = i;
$$;

insert into auth.users (id, email) values ('aaaa2929-0000-0000-0000-000000000001', 'teste-cofre-inter@local.test');
insert into config (user_id) values ('aaaa2929-0000-0000-0000-000000000001');
insert into conexoes_pluggy (user_id, item_id, banco, ultima_atualizacao) values
  ('aaaa2929-0000-0000-0000-000000000001', 'item-inter', 'Inter', now());
insert into contas_pluggy (user_id, conta_pluggy_id, item_id, banco, tipo, subtipo, eh_poupanca, taxa, indexador, situacao) values
  ('aaaa2929-0000-0000-0000-000000000001', 'cc-inter', 'item-inter', 'Inter', 'BANK', 'CHECKING_ACCOUNT', false, null, null, null),
  ('aaaa2929-0000-0000-0000-000000000001', 'cofre-inter', 'item-inter', 'Inter', 'INVESTMENT', 'CDB', true, 100, 'CDI', 'ACTIVE');

-- 1a rodada: so o lado da conta corrente chegou (o cofrinho vem depois).
insert into transacoes_bancarias (id, user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, tipo_operacao, transferencia_propria) values
  ('29000000-0000-0000-0000-000000000001', 'aaaa2929-0000-0000-0000-000000000001', 'c1', 'c1', 'cc-inter', 'BANK', current_date - 5, 200.00, 'despesa', 'APLICACAO CDB PORQUINHO', 'OUTROS', null);
select casar_transacoes_bancarias('aaaa2929-0000-0000-0000-000000000001');
select is(pg_temp.estado('29000000-0000-0000-0000-000000000001'), 'confirmada/avulso', 'conta corrente: Guardar pela regra do CDB');

-- 2a rodada: chega o movimento do cofrinho (mesmo valor e dia).
insert into transacoes_bancarias (id, user_id, pluggy_id, chave_dedupe, conta_pluggy_id, tipo_conta, data, valor, sentido, descricao, tipo_operacao, transferencia_propria) values
  ('29000000-0000-0000-0000-000000000002', 'aaaa2929-0000-0000-0000-000000000001', 'v1', 'v1', 'cofre-inter', 'INVESTMENT', current_date - 5, 200.00, 'receita', 'Aplicação', 'APLICACAO', true);
select casar_transacoes_bancarias('aaaa2929-0000-0000-0000-000000000001');
select isnt(pg_temp.estado('29000000-0000-0000-0000-000000000002'), 'confirmada/avulso', 'cofrinho nao vira um segundo Guardar');
select is(pg_temp.estado('29000000-0000-0000-0000-000000000002'), 'vinculada/interna', 'cofrinho fica como movimentacao interna');
select is((select count(*)::int from avulsos where user_id = 'aaaa2929-0000-0000-0000-000000000001'), 1, 'um lancamento so');
select is((select count(*)::int from v_fluxo where user_id = 'aaaa2929-0000-0000-0000-000000000001'), 1, 'a aplicacao conta uma vez no fluxo');

select * from finish();
rollback;
