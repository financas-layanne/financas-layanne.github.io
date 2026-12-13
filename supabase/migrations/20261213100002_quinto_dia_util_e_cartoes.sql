-- Regra confirmada pela dona (ESPECIFICACAO.md 15.1), substitui o "dia 4":
--
-- 1. SALARIO NO 5o DIA UTIL do proprio mes, contado como a CLT conta (segunda
--    a sabado, sem domingos e sem feriados nacionais). Se o 5o dia util cai
--    num dia sem expediente bancario (sabado, ou Carnaval/Corpus Christi, que
--    nao sao feriados legais mas fecham o banco), o deposito vem no dia
--    bancario anterior. Conferido com o deposito real de dez/2026: 5o dia util
--    = sabado 05/12, deposito na sexta 04/12.
--    O deposito nunca acontece antes do dia 4 (mes que comeca numa terca:
--    o 5o dia util e o sabado 5 e o deposito vem na sexta 4), entao a
--    FRONTEIRA FIXA DO CICLO no dia 4 (migration 20261213100001) continua
--    valendo: o salario de M sempre cai dentro do ciclo M. dia_salario()
--    passa a significar "dia em que o ciclo comeca" e segue 4.
--    Feriados estaduais/municipais nao sao considerados (no maximo 1 dia de
--    diferenca na previsao; o casamento usa o deposito real).
--
-- 2. CARTOES FECHAM NO DIA 1 e vencem dias depois no MESMO mes (Nubank 8,
--    Inter 7, Itau 10). O motor herdado supunha vencimento < fechamento e
--    somava sempre um mes ao fechamento: com fecha 1/vence 8 o vencimento
--    sairia um mes atrasado. fatura_vence passa a ser o primeiro dia de
--    vencimento DEPOIS do fechamento (mesmo resultado para fecha 27/vence 3).
--    O motor tem um so calendario de cartao (config); padrao fecha 1/vence 8
--    (Nubank, o cartao principal).

-- Domingo de Pascoa (algoritmo de Meeus/Jones/Butcher, calendario gregoriano).
create or replace function pascoa(ano int)
returns date language sql immutable as $$
  with a as (
    select ano % 19 as a, ano / 100 as b, ano % 100 as c
  ), b as (
    select a, b, c, b / 4 as d, b % 4 as e, (b + 8) / 25 as f from a
  ), c as (
    select a, b, c, d, e, (19 * a + b - d - (b - f + 1) / 3 + 15) % 30 as h,
           c / 4 as i, c % 4 as k from b
  ), d as (
    select a, h, (32 + 2 * e + 2 * i - h - k) % 7 as l from c
  ), e as (
    select h, l, (a + 11 * h + 22 * l) / 451 as m from d
  )
  select make_date(ano, (h + l - 7 * m + 114) / 31, (h + l - 7 * m + 114) % 31 + 1) from e;
$$;

-- Feriados nacionais (lei): fixos + Sexta-feira Santa.
create or replace function feriado_nacional(d date)
returns boolean language sql immutable as $$
  select to_char(d, 'MM-DD') in ('01-01', '04-21', '05-01', '09-07', '10-12',
                                 '11-02', '11-15', '11-20', '12-25')
      or d = pascoa(extract(year from d)::int) - 2;
$$;

-- Dia sem expediente bancario: fim de semana, feriado nacional, segunda e
-- terca de Carnaval e Corpus Christi.
create or replace function sem_expediente_bancario(d date)
returns boolean language sql immutable as $$
  select extract(isodow from d) in (6, 7)
      or feriado_nacional(d)
      or d - pascoa(extract(year from d)::int) in (-48, -47, 60);
$$;

create or replace function data_recebimento(mes date)
returns date language sql immutable as $$
  with prazo as (
    select g::date as d
    from generate_series(date_trunc('month', mes)::date,
                         date_trunc('month', mes)::date + 20, interval '1 day') g
    where extract(isodow from g) <> 7 and not feriado_nacional(g::date)
    order by g
    offset 4 limit 1
  )
  select max(g::date)
  from prazo, generate_series(prazo.d - 10, prazo.d, interval '1 day') g
  where not sem_expediente_bancario(g::date);
$$;

-- Vencimento: o primeiro dia_vencimento DEPOIS do fechamento.
create or replace function fatura_vence(compra date, uid uuid)
returns date language sql stable as $$
  select case when v.no_mes > v.fecha then v.no_mes
              else (v.no_mes + interval '1 month')::date end
  from (
    select fatura_fecha(compra, uid) as fecha,
           date_trunc('month', fatura_fecha(compra, uid))::date + (c.dia_vencimento - 1) as no_mes
    from config c
    where c.user_id = uid
  ) v;
$$;

revoke all on function pascoa(int) from public, anon;
revoke all on function feriado_nacional(date) from public, anon;
revoke all on function sem_expediente_bancario(date) from public, anon;
grant execute on function pascoa(int) to authenticated;
grant execute on function feriado_nacional(date) to authenticated;
grant execute on function sem_expediente_bancario(date) to authenticated;

alter table config alter column dia_fechamento set default 1;
alter table config alter column dia_vencimento set default 8;
-- Linhas que ainda estao com o padrao anterior (ninguem salvou a Configuracao).
update config set dia_fechamento = 1, dia_vencimento = 8
where dia_fechamento = 27 and dia_vencimento = 4;
